locals {
  metadata = {
    package = "terraform-aws-elasticache"
    version = trimspace(file("${path.module}/../../VERSION"))
    module  = basename(path.module)
    name    = local.id
  }
  module_tags = var.module_tags_enabled ? {
    "module.terraform.io/package"   = local.metadata.package
    "module.terraform.io/version"   = local.metadata.version
    "module.terraform.io/name"      = local.metadata.module
    "module.terraform.io/full-name" = "${local.metadata.package}/${local.metadata.module}"
    "module.terraform.io/instance"  = local.metadata.name
  } : {}
}

locals {
  # INFO: IAM-enabled users require the user ID and the username to be identical.
  id = (var.id != null
    ? var.id
    : (var.authentication.mode == "iam"
      ? var.name
      : "${var.engine}-${var.name}"
    )
  )
}


###################################################
# User of ElastiCache for Redis
###################################################
# INFO: Not supported attributes
# - `no_password_required`
# - `passwords`
resource "aws_elasticache_user" "this" {
  region = var.region

  engine    = var.engine
  user_id   = local.id
  user_name = var.name

  access_string = var.access_string

  passwords_wo         = var.password_wo
  passwords_wo_version = var.password_wo_version

  dynamic "authentication_mode" {
    for_each = var.password_wo_version != null ? [] : [var.authentication]

    content {
      type = authentication_mode.value.mode
      passwords = (authentication_mode.value.mode == "password"
        ? authentication_mode.value.passwords
        : null
      )
    }
  }

  tags = merge(
    {
      "Name" = local.metadata.name
    },
    local.module_tags,
    var.tags,
  )
}
