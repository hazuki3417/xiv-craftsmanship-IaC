resource "aws_security_group" "app" {
  name        = "xiv-craftsmanship-production-app"
  description = "Public HTTP and HTTPS for the reverse proxy"
  vpc_id      = aws_vpc.production.id

  tags = {
    Name = "xiv-craftsmanship-production-app"
  }
}

resource "aws_vpc_security_group_ingress_rule" "http" {
  security_group_id = aws_security_group.app.id
  description       = "Public HTTP for redirect and ACME"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_ingress_rule" "https" {
  security_group_id = aws_security_group.app.id
  description       = "Public HTTPS"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_egress_rule" "internet" {
  security_group_id = aws_security_group.app.id
  description       = "Outbound connectivity for SSM, GHCR and OS updates"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
