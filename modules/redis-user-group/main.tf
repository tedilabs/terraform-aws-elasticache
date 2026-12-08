locals {
  metadata = {
    package = "terraform-aws-elasticache"
    version = trimspace(file("${path.module}/../../VERSION"))
    module  = basename(path.module)
    name    = var.name
  }
  module_tags = var.module_tags_enabled ? {
    "module.terraform.io/package"   = local.metadata.package
    "module.terraform.io/version"   = local.metadata.version
    "module.terraform.io/name"      = local.metadata.module
    "module.terraform.io/full-name" = "${local.metadata.package}/${local.metadata.module}"
    "module.terraform.io/instance"  = local.metadata.name
  } : {}
}


###################################################
# User Group of ElastiCache for Redis
###################################################
# INFO: `user_ids` is set only on creation. Users are managed with
# `aws_elasticache_user_group_association`. A REDIS user group must always
# contain a user whose user name is `default`, so it is created with the AWS
# default user `default`.
resource "aws_elasticache_user_group" "this" {
  region = var.region

  engine        = var.engine
  user_group_id = var.name
  user_ids      = var.engine == "redis" ? ["default"] : null

  tags = merge(
    {
      "Name" = local.metadata.name
    },
    local.module_tags,
    var.tags,
  )

  lifecycle {
    ignore_changes = [user_ids]
  }
}

resource "aws_elasticache_user_group_association" "this" {
  for_each = var.users

  region = var.region

  user_group_id = aws_elasticache_user_group.this.user_group_id
  user_id       = each.value
}
