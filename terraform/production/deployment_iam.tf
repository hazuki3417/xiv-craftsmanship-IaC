data "aws_partition" "current" {}

data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"

  lifecycle {
    postcondition {
      condition     = contains(self.client_id_list, "sts.amazonaws.com")
      error_message = "The existing GitHub OIDC provider must allow sts.amazonaws.com."
    }
  }
}

data "aws_iam_policy_document" "deployment_assume_role" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [data.aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:hazuki3417/xiv-craftsmanship-IaC:environment:production"]
    }
  }
}

resource "aws_iam_role" "deployment" {
  name                 = "xiv-craftsmanship-production-deployment"
  assume_role_policy   = data.aws_iam_policy_document.deployment_assume_role.json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "deployment" {
  statement {
    sid     = "RunShellCommandOnProductionHost"
    actions = ["ssm:SendCommand"]

    resources = [
      aws_instance.app.arn,
      "arn:${data.aws_partition.current.partition}:ssm:${var.aws_region}::document/AWS-RunShellScript",
    ]
  }

  statement {
    sid       = "ReadCommandResult"
    actions   = ["ssm:GetCommandInvocation"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "deployment" {
  name   = "production-deployment"
  role   = aws_iam_role.deployment.id
  policy = data.aws_iam_policy_document.deployment.json
}
