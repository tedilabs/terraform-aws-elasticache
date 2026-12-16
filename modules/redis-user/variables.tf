variable "region" {
  description = "(Optional) The region in which to create the module resources. If not provided, the module resources will be created in the provider's configured region."
  type        = string
  default     = null
  nullable    = true
}

variable "engine" {
  description = "(Optional) The cache engine for the ElastiCache user. Valid values are `redis` and `valkey`. Defaults to `valkey`."
  type        = string
  default     = "valkey"
  nullable    = false

  validation {
    condition     = contains(["redis", "valkey"], var.engine)
    error_message = "Valid values for `engine` are `redis` and `valkey`."
  }
}

variable "name" {
  description = "(Required) The username of the ElastiCache user. It can have up to 40 characters, and must begin with a letter. It should not end with a hyphen or contain two consecutive hyphens. Valid characters: A-Z, a-z, 0-9, and - (hyphen)."
  type        = string
  nullable    = false
}

variable "id" {
  description = "(Optional) The ID of the ElastiCache user. It can have up to 40 characters, and must begin with a letter. It should not end with a hyphen or contain two consecutive hyphens. Valid characters: A-Z, a-z, 0-9, and - (hyphen). If not provided, defaults to `{engine}-{name}`, or to `name` when `authentication.mode` is `iam` because IAM-enabled users require the same user ID and username."
  type        = string
  default     = null
  nullable    = true

  validation {
    condition     = var.id == null || var.authentication.mode != "iam" || var.id == var.name
    error_message = "`id` must be the same as `name` when `authentication.mode` is `iam`."
  }
}

# INFO: https://docs.aws.amazon.com/AmazonElastiCache/latest/red-ug/Clusters.RBAC.html#Access-string
variable "access_string" {
  description = "(Optional) Access permissions string used for this user. Defaults to `off -@all`."
  type        = string
  default     = "off -@all"
  nullable    = false
}

variable "authentication" {
  description = <<EOF
  (Optional) A configuration of authentication for this user. `authentication` as defined below.
    (Optional) `mode` - The authentication mode. Valid values are `iam`, `no-password-required`, and `password`. Defaults to `iam`.
    (Optional) `passwords` - A set of up to two passwords for this user. Required if `mode` is set to `password` and `password_wo` is not specified.
  EOF
  type = object({
    mode      = optional(string, "iam")
    passwords = optional(set(string), [])
  })
  default  = {}
  nullable = false

  validation {
    condition     = contains(["iam", "no-password-required", "password"], var.authentication.mode)
    error_message = "Valid values for `authentication.mode` are `iam`, `no-password-required`, and `password`."
  }
  validation {
    condition     = !(var.engine == "valkey" && var.authentication.mode == "no-password-required")
    error_message = "Valkey users must use password or IAM authentication."
  }
  validation {
    condition     = !(var.authentication.mode == "password" && length(var.authentication.passwords) == 0 && var.password_wo_version == null)
    error_message = "Provide legacy passwords or write-only authentication when `authentication.mode` is set to `password`."
  }
  validation {
    condition     = var.password_wo_version == null || (var.authentication.mode == "password" && length(var.authentication.passwords) == 0)
    error_message = "Write-only authentication requires `authentication.mode = password` and empty `authentication.passwords`."
  }
}

variable "password_wo" {
  description = "(Optional) A single write-only password for the ElastiCache user. Must be between 16 and 128 characters in length. This argument is ephemeral and must be specified together with `password_wo_version`. Can be specified only if `authentication.mode` is set to `password`. Cannot be specified with `authentication.passwords`."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true

  validation {
    condition     = (var.password_wo != null) == (var.password_wo_version != null)
    error_message = "`password_wo` and `password_wo_version` must be supplied together."
  }
  validation {
    condition     = var.password_wo == null ? true : length(var.password_wo) >= 16 && length(var.password_wo) <= 128
    error_message = "`password_wo` must contain from 16 to 128 characters."
  }
}

variable "password_wo_version" {
  description = "(Optional) The version number of the write-only password. Required if `password_wo` is specified. Must be a positive integer known at plan time. Increment this value to update the password."
  type        = number
  default     = null
  nullable    = true

  validation {
    condition     = var.password_wo_version == null ? true : var.password_wo_version > 0 && floor(var.password_wo_version) == var.password_wo_version
    error_message = "`password_wo_version` must be a positive integer."
  }
}

variable "tags" {
  description = "(Optional) A map of tags to add to all resources."
  type        = map(string)
  default     = {}
  nullable    = false
}

variable "module_tags_enabled" {
  description = "(Optional) Whether to create AWS Resource Tags for the module information."
  type        = bool
  default     = true
  nullable    = false
}


###################################################
# Resource Group
###################################################

variable "resource_group" {
  description = <<EOF
  (Optional) A configuration of Resource Group for this module. `resource_group` as defined below.
    (Optional) `enabled` - Whether to create Resource Group to find and group AWS resources which are created by this module. Defaults to `true`.
    (Optional) `name` - The name of Resource Group. A Resource Group name can have a maximum of 127 characters, including letters, numbers, hyphens, dots, and underscores. The name cannot start with `AWS` or `aws`. If not provided, a name will be generated using the module name and instance name.
    (Optional) `description` - The description of Resource Group. Defaults to `Managed by Terraform.`.
  EOF
  type = object({
    enabled     = optional(bool, true)
    name        = optional(string, "")
    description = optional(string, "Managed by Terraform.")
  })
  default  = {}
  nullable = false
}
