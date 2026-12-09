resource "aws_eip" "app" {
  domain = "vpc"

  tags = {
    Name = "xiv-craftsmanship-production-app"
  }

  depends_on = [aws_internet_gateway.production]
}

resource "aws_eip_association" "app" {
  instance_id   = aws_instance.app.id
  allocation_id = aws_eip.app.id
}

resource "aws_route53_record" "app" {
  zone_id         = var.route53_zone_id
  name            = var.domain_name
  type            = "A"
  ttl             = 300
  records         = [aws_eip.app.public_ip]
  allow_overwrite = false

  depends_on = [aws_eip_association.app]
}
