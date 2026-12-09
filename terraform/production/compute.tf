data "aws_ssm_parameter" "ubuntu_ami" {
  count = var.ami_id == null ? 1 : 0
  name  = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

resource "aws_instance" "app" {
  ami                         = var.ami_id == null ? data.aws_ssm_parameter.ubuntu_ami[0].value : var.ami_id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public.id
  vpc_security_group_ids      = [aws_security_group.app.id]
  associate_public_ip_address = true
  iam_instance_profile        = aws_iam_instance_profile.app.name
  user_data                   = file("${path.module}/templates/cloud-init.sh")
  user_data_replace_on_change = true

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.root_volume_size
    encrypted             = true
    delete_on_termination = true
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  tags = {
    Name  = "xiv-craftsmanship-production-app"
    Stage = "production"
  }

  depends_on = [
    aws_route_table_association.public,
    aws_route.internet,
    aws_vpc_security_group_egress_rule.internet,
    aws_iam_role_policy_attachment.ssm,
  ]
}
