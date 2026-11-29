# Public entry point: an Application Load Balancer with a DNS-validated ACM
# certificate. HTTP redirects to HTTPS. /metrics is never forwarded;
# /bootstrap only with the bootstrap token while enable_bootstrap is true.

data "aws_route53_zone" "main" {
  name         = var.route53_zone_name
  private_zone = false
}

# ── Certificate ───────────────────────────────────────────────────────────────

resource "aws_acm_certificate" "palace" {
  domain_name       = var.domain
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "cert_validation" {
  for_each = {
    for o in aws_acm_certificate.palace.domain_validation_options : o.domain_name => {
      name   = o.resource_record_name
      type   = o.resource_record_type
      record = o.resource_record_value
    }
  }

  zone_id         = data.aws_route53_zone.main.zone_id
  name            = each.value.name
  type            = each.value.type
  records         = [each.value.record]
  ttl             = 300
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "palace" {
  certificate_arn         = aws_acm_certificate.palace.arn
  validation_record_fqdns = [for r in aws_route53_record.cert_validation : r.fqdn]
}

# ── Load balancer ─────────────────────────────────────────────────────────────

resource "aws_lb" "palace" {
  name                       = "${var.name}-alb"
  load_balancer_type         = "application"
  subnets                    = aws_subnet.public[*].id
  security_groups            = [aws_security_group.alb.id]
  drop_invalid_header_fields = true
}

resource "aws_lb_target_group" "palace" {
  name                 = "${var.name}-tg"
  port                 = 8080
  protocol             = "HTTP"
  target_type          = "ip"
  vpc_id               = aws_vpc.main.id
  deregistration_delay = 30

  health_check {
    path                = "/readyz"
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.palace.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.palace.arn
  port              = 443
  protocol          = "HTTPS"
  # TLS 1.3 and 1.2 only.
  ssl_policy      = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn = aws_acm_certificate_validation.palace.certificate_arn

  routing_http_response_strict_transport_security_header_value = "max-age=31536000; includeSubDomains"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.palace.arn
  }
}

# Priority 10: the first-admin call, only with the right token and only while
# bootstrap is enabled. Palace checks the token again itself.
resource "aws_lb_listener_rule" "bootstrap" {
  count        = var.enable_bootstrap ? 1 : 0
  listener_arn = aws_lb_listener.https.arn
  priority     = 10

  condition {
    path_pattern {
      values = ["/bootstrap"]
    }
  }

  condition {
    http_header {
      http_header_name = "X-Bootstrap-Token"
      values           = [random_id.bootstrap_token.hex]
    }
  }

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.palace.arn
  }
}

# Priority 20: everything else on these paths gets a 404.
resource "aws_lb_listener_rule" "private_paths" {
  listener_arn = aws_lb_listener.https.arn
  priority     = 20

  condition {
    path_pattern {
      values = ["/metrics", "/metrics/*", "/bootstrap", "/bootstrap/*"]
    }
  }

  action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "Not Found"
      status_code  = "404"
    }
  }
}

# ── DNS ───────────────────────────────────────────────────────────────────────

resource "aws_route53_record" "palace" {
  zone_id = data.aws_route53_zone.main.zone_id
  name    = var.domain
  type    = "A"

  alias {
    name                   = aws_lb.palace.dns_name
    zone_id                = aws_lb.palace.zone_id
    evaluate_target_health = true
  }
}
