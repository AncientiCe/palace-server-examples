output "url" {
  description = "Palace Server URL for your clients."
  value       = "https://${var.domain}"
}

output "db_setup_command" {
  description = "Run once after the first apply: creates the extensions and the palace_app role."
  value = join(" ", [
    "aws ecs run-task",
    "--region ${var.region}",
    "--cluster ${aws_ecs_cluster.main.name}",
    "--task-definition ${aws_ecs_task_definition.db_setup.family}",
    "--launch-type FARGATE",
    "--network-configuration 'awsvpcConfiguration={subnets=[${join(",", aws_subnet.private[*].id)}],securityGroups=[${aws_security_group.db_setup.id}],assignPublicIp=DISABLED}'",
    "--query 'tasks[0].taskArn' --output text",
  ])
}

output "bootstrap_command" {
  description = "Run once from your machine to create the first admin (edit the three values)."
  value = var.enable_bootstrap ? join(" ", [
    "curl -sS -X POST https://${var.domain}/bootstrap",
    "-H \"X-Bootstrap-Token: $(terraform output -raw bootstrap_token)\"",
    "-H 'Content-Type: application/json'",
    "-d '{\"org_name\":\"Your Co\",\"org_slug\":\"yourco\",\"admin_email\":\"you@yourco.com\"}'",
  ]) : "Bootstrap is off (enable_bootstrap = false)."
}

output "bootstrap_token" {
  description = "Token for the X-Bootstrap-Token header. Read it with terraform output -raw bootstrap_token."
  value       = random_id.bootstrap_token.hex
  sensitive   = true
}

output "log_group" {
  description = "CloudWatch log group for Palace and the setup task."
  value       = aws_cloudwatch_log_group.palace.name
}
