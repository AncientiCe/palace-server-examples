# ECS on Fargate: the Palace Server service and the one-off database setup
# task. Both start with a small init container that downloads the RDS
# certificate bundle, so the database connection can use sslmode=verify-full.

resource "aws_cloudwatch_log_group" "palace" {
  name              = "/ecs/${var.name}"
  retention_in_days = var.log_retention_days
}

resource "aws_ecs_cluster" "main" {
  name = var.name
}

# ── IAM ───────────────────────────────────────────────────────────────────────
# Execution roles let ECS pull images, write logs and read exactly the secrets
# each task needs. The containers themselves get no AWS permissions.

data "aws_iam_policy_document" "ecs_tasks_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "palace_execution" {
  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.palace.arn}:*"]
  }

  statement {
    actions = ["secretsmanager:GetSecretValue"]
    resources = [
      aws_secretsmanager_secret.license_key.arn,
      aws_secretsmanager_secret.jwt_secret.arn,
      aws_secretsmanager_secret.database_url.arn,
      aws_secretsmanager_secret.bootstrap_token.arn,
    ]
  }
}

resource "aws_iam_role" "palace_execution" {
  name               = "${var.name}-execution"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks_assume.json
}

resource "aws_iam_role_policy" "palace_execution" {
  name   = "logs-and-secrets"
  role   = aws_iam_role.palace_execution.id
  policy = data.aws_iam_policy_document.palace_execution.json
}

data "aws_iam_policy_document" "db_setup_execution" {
  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.palace.arn}:*"]
  }

  statement {
    actions = ["secretsmanager:GetSecretValue"]
    resources = [
      aws_db_instance.pg.master_user_secret[0].secret_arn,
      aws_secretsmanager_secret.app_db_password.arn,
    ]
  }
}

resource "aws_iam_role" "db_setup_execution" {
  name               = "${var.name}-db-setup-execution"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks_assume.json
}

resource "aws_iam_role_policy" "db_setup_execution" {
  name   = "logs-and-secrets"
  role   = aws_iam_role.db_setup_execution.id
  policy = data.aws_iam_policy_document.db_setup_execution.json
}

# ── Shared container pieces ───────────────────────────────────────────────────

locals {
  rds_ca_url = "https://truststore.pki.rds.amazonaws.com/${var.region}/${var.region}-bundle.pem"

  hardened = {
    readonlyRootFilesystem = true
    linuxParameters = {
      capabilities = { drop = ["ALL"] }
    }
  }

  # Downloads the RDS CA bundle into the shared task volume, then exits.
  # It runs as root only because Fargate creates the volume owned by root;
  # it has no capabilities and a read-only root filesystem.
  rds_ca_container = merge(local.hardened, {
    name      = "rds-ca"
    image     = var.curl_image
    essential = false
    user      = "0:0"
    command   = ["-fsS", "--retry", "5", "-o", local.rds_ca_file, local.rds_ca_url]
    mountPoints = [{
      sourceVolume  = "rds-ca"
      containerPath = local.rds_ca_dir
      readOnly      = false
    }]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.palace.name
        awslogs-region        = var.region
        awslogs-stream-prefix = "rds-ca"
      }
    }
  })

  palace_environment = concat(
    [
      { name = "PALACE_PUBLIC_URL", value = "https://${var.domain}" },
      { name = "PALACE_DB_MAX_CONNECTIONS", value = "10" },
    ],
    var.monthly_license ? [
      { name = "PALACE_LICENSE_API_URL", value = "https://api.palacememory.com/api/licenses/validate" },
    ] : [],
  )

  palace_secrets = concat(
    [
      { name = "DATABASE_URL", valueFrom = aws_secretsmanager_secret.database_url.arn },
      { name = "PALACE_LICENSE_KEY", valueFrom = aws_secretsmanager_secret.license_key.arn },
      { name = "PALACE_JWT_SECRET", valueFrom = aws_secretsmanager_secret.jwt_secret.arn },
    ],
    var.enable_bootstrap ? [
      { name = "PALACE_BOOTSTRAP_TOKEN", valueFrom = aws_secretsmanager_secret.bootstrap_token.arn },
    ] : [],
  )
}

# ── Palace Server ─────────────────────────────────────────────────────────────

resource "aws_ecs_task_definition" "palace" {
  family                   = var.name
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.task_cpu
  memory                   = var.task_memory
  execution_role_arn       = aws_iam_role.palace_execution.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = var.cpu_architecture
  }

  volume {
    name = "rds-ca"
  }

  container_definitions = jsonencode([
    local.rds_ca_container,
    merge(local.hardened, {
      name      = "palace-server"
      image     = "ghcr.io/ancientice/palace-server:${var.palace_version}"
      essential = true
      user      = "10001:10001"
      portMappings = [{
        containerPort = 8080
        protocol      = "tcp"
      }]
      environment = local.palace_environment
      secrets     = local.palace_secrets
      mountPoints = [{
        sourceVolume  = "rds-ca"
        containerPath = local.rds_ca_dir
        readOnly      = true
      }]
      dependsOn = [{
        containerName = "rds-ca"
        condition     = "SUCCESS"
      }]
      healthCheck = {
        command     = ["CMD-SHELL", "curl -sf http://127.0.0.1:8080/readyz || exit 1"]
        interval    = 15
        timeout     = 5
        retries     = 3
        startPeriod = 60
      }
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.palace.name
          awslogs-region        = var.region
          awslogs-stream-prefix = "palace"
        }
      }
    }),
  ])
}

resource "aws_ecs_service" "palace" {
  name            = var.name
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.palace.arn
  desired_count   = var.desired_count
  launch_type     = "FARGATE"

  health_check_grace_period_seconds = 120

  network_configuration {
    subnets          = aws_subnet.private[*].id
    security_groups  = [aws_security_group.palace.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.palace.arn
    container_name   = "palace-server"
    container_port   = 8080
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  depends_on = [aws_lb_listener.https]
}

# ── One-off database setup task ───────────────────────────────────────────────
# Not a service: run it once with the db_setup_command output.

resource "aws_ecs_task_definition" "db_setup" {
  family                   = "${var.name}-db-setup"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 256
  memory                   = 512
  execution_role_arn       = aws_iam_role.db_setup_execution.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = var.cpu_architecture
  }

  volume {
    name = "rds-ca"
  }

  container_definitions = jsonencode([
    local.rds_ca_container,
    merge(local.hardened, {
      name       = "db-setup"
      image      = var.psql_image
      essential  = true
      user       = "999:999" # the postgres user in the official image
      entryPoint = ["sh", "-c"]
      command    = [file("${path.module}/db-setup.sh")]
      environment = [
        { name = "PGHOST", value = aws_db_instance.pg.address },
        { name = "PGPORT", value = tostring(aws_db_instance.pg.port) },
        { name = "PGDATABASE", value = aws_db_instance.pg.db_name },
        { name = "PGSSLMODE", value = "verify-full" },
        { name = "PGSSLROOTCERT", value = local.rds_ca_file },
      ]
      secrets = [
        { name = "PGUSER", valueFrom = "${aws_db_instance.pg.master_user_secret[0].secret_arn}:username::" },
        { name = "PGPASSWORD", valueFrom = "${aws_db_instance.pg.master_user_secret[0].secret_arn}:password::" },
        { name = "APP_DB_PASSWORD", valueFrom = aws_secretsmanager_secret.app_db_password.arn },
      ]
      mountPoints = [{
        sourceVolume  = "rds-ca"
        containerPath = local.rds_ca_dir
        readOnly      = true
      }]
      dependsOn = [{
        containerName = "rds-ca"
        condition     = "SUCCESS"
      }]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.palace.name
          awslogs-region        = var.region
          awslogs-stream-prefix = "db-setup"
        }
      }
    }),
  ])
}
