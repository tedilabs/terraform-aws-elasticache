# Write-only ElastiCache credentials

Both `redis-cluster` and `redis-user` accept `password_wo`, a sensitive, ephemeral
string, and `password_wo_version`, a non-secret positive integer. Supply both or
neither. A non-null revision selects write-only authentication and must be known
at plan time. Keep it in configuration or CI; never derive it from the password,
a password hash, or another ephemeral value.

The modules require Terraform >= 1.16. The AWS provider minimum is 6.62 for
`redis-cluster` and 6.41 for `redis-user`, including callers using legacy inputs.
Existing resource addresses and legacy authentication inputs are preserved.

## Selecting authentication

- Cluster: enable `encryption_in_transit.enabled`, omit `password` and
  `user_groups`, and supply the two write-only inputs. Credentials must contain
  16–128 characters and satisfy ElastiCache AUTH character restrictions.
- User: set `authentication = { mode = "password" }` with empty/omitted
  `authentication.passwords`, and supply the two write-only inputs. This path
  accepts **one password**, 16–128 characters long. The module omits the entire
  provider `authentication_mode` block because it conflicts with `passwords_wo`.
- Existing User callers can still supply one or two passwords using
  `authentication.passwords`. IAM and Redis `no-password-required` authentication
  retain the normal block and cannot be combined with write-only inputs. Valkey
  does not support `no-password-required`.
- The User `authentication` output reports provider metadata (`mode` and
  `password_count`), not the ephemeral secret. Missing metadata produces null
  fields; metadata not yet read from the provider remains unknown during plan.

## Retrieving a pinned secret at the caller

Use a durable secret that clients can also retrieve. This example assumes the
secret is a plain password string and all named inputs are declared by the caller.
Select a module release containing the write-only inputs.

```hcl
ephemeral "aws_secretsmanager_secret_version" "cache" {
  secret_id  = var.cache_secret_arn
  version_id = var.cache_secret_version_id
}

module "cluster" {
  source = "tedilabs/elasticache/aws//modules/redis-cluster"

  name               = "application-cache"
  subnet_group       = var.cache_subnet_group
  node_instance_type = "cache.t4g.micro"
  engine             = { type = "valkey", version = "8.0" }

  encryption_in_transit = { enabled = true, mode = "required" }

  password_wo              = ephemeral.aws_secretsmanager_secret_version.cache.secret_string
  password_wo_version      = var.cache_password_revision
  password_update_strategy = "ROTATE"
}
```

For a User, pass the same two inputs and `authentication = { mode = "password" }`
to `tedilabs/elasticache/aws//modules/redis-user`. Use separate secrets for distinct
credentials. `cache_secret_version_id` is a pinned, non-secret Secrets Manager
version ID; `cache_password_revision` is a separately controlled integer.

Alternatively, pass an ephemeral root input:

```hcl
variable "cache_password" {
  type      = string
  sensitive = true
  ephemeral = true
}
```

Every intermediate module input carrying that secret must also be ephemeral.
An ordinary Secrets Manager data source or a managed random password can still
persist the secret upstream, even when the ElastiCache destination is write-only.

## Rotation and saved plans

1. Publish the next password to its durable secret source and pin its version.
2. Increment `password_wo_version` and plan/apply. Changing only the secret or
   moving Secrets Manager `AWSCURRENT` does not trigger a credential update.
3. For Cluster rotation, coordinate client rollout using the existing
   `password_update_strategy`. When finalizing `ROTATE` with `SET`, increment the
   revision **again**, even if the password is unchanged. The provider reads the
   write-only value on revision changes; a strategy-only update can otherwise
   send an empty legacy token (observed in provider source, not live AWS).

For AUTH-to-RBAC migration, set `password_update_strategy = "DELETE"`, omit
`password`, `password_wo`, and `password_wo_version`, and supply `user_groups`.
DELETE retains its strategy with no credential arguments. Merely removing the
password input is not the disable-auth workflow.

Ephemeral values are not saved in a plan and must be available again at apply.
For a root input, supply `TF_VAR_cache_password` through the same secret injection
mechanism for both `terraform plan -out=plan.bin` and `terraform apply plan.bin`.
For the ephemeral Secrets Manager resource, retain access to the pinned version
at apply time. Do not print secrets or enable debug logging while checking this.

## Migration and verification limits

Switching from legacy credentials does not scrub historical state, saved plans,
logs, or secrets persisted by upstream resources. In particular, the User
provider read path copies existing `authentication_mode.0.passwords` into the
refreshed optional/computed block. A legacy-to-write-only migration can retain
old passwords in **current** state as well. This feature does not promise
state-free migration; inspect state securely and rotate previously stored
credentials according to your state/artifact retention policy.

When switching password and IAM modes, preserve a compatible explicit `id`:
IAM requires the user ID to equal the username, while the default password-mode
ID includes the engine prefix. An ID change replaces the user.

The module tests use mock providers to check configuration, validation, metadata,
and Terraform plan/state handling. They do not exercise AWS API calls, provider
read/update behavior, client connectivity, or Secrets Manager retrieval. Live
rotation, password/IAM transitions, legacy migration cleanup, and saved-plan apply
with a pinned external secret still require an integration environment. Do not
infer uninterrupted access or state cleanup from passing mock tests.

References: [design issue](https://github.com/tedilabs/terraform-aws-elasticache/issues/9),
[Terraform write-only arguments](https://developer.hashicorp.com/terraform/language/resources/ephemeral/write-only),
[AWS User resource](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/elasticache_user),
[AWS replication group resource](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/elasticache_replication_group).
