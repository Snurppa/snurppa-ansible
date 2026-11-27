# aws role

Installs [aws-vault](https://github.com/ByteNess/aws-vault) (ByteNess fork, brew latest).
`~/.aws/config` is **not** managed by ansible: accounts and roles change too often.

## Why aws-vault

`aws sso login` leaves your login token in a plain file (`~/.aws/sso/`) that any program running as you can read.
aws-vault keeps it in an auto-locking Keychain instead. Never run `aws sso login`.

Only a speed bump: while the Keychain is unlocked, programs running as you can still ask aws-vault for
credentials. Real isolation = run them in a VM, or give them a narrow role only.

Lock timeout in seconds (900 = 15 min and on sleep):
`security set-keychain-settings -lut 900 ~/Library/Keychains/aws-vault.keychain-db`

## Three kinds of credentials

| # | What | Made by (AWS API call) | Lasts | Reach |
|---|------|------------------------|-------|-------|
| 1 | SSO login token | `sso-oidc:CreateToken` (the browser login) | hours, renewable | **every** role assigned to you |
| 2 | Role credentials | `sso:GetRoleCredentials` (token + account + role) | 1-12 h | one role, one account |
| 3 | Chained role credentials | `sts:AssumeRole` (from #2 into another role) | max 1 h | that role only |

`aws-vault list` shows #1 as `oidc:...` and #2 as `sso.GetRoleCredentials`.
Signing in "with" a narrow role does not narrow #1. Give programs (agents) only #2 or #3, never #1.

## What happens on `aws --profile acme-prod s3 ls`

You already signed in once (#1, `oidc:acme`). `acme-prod` has only a `credential_process`, so the CLI asks aws-vault:

```mermaid
sequenceDiagram
    participant CLI as aws CLI
    participant AV as aws-vault
    participant KC as Keychain
    participant IDC as Identity Center
    participant S3

    CLI->>AV: aws-vault export acme-prod-sso
    AV->>KC: unlock (password / Touch ID if locked)
    AV->>KC: cached role credentials (#2)?
    alt cached and still valid
        KC-->>AV: credentials
    else expired or missing
        AV->>KC: login token (#1)?
        opt no valid login token
            AV->>IDC: browser sign-in, sso-oidc CreateToken
            AV->>KC: store login token
        end
        AV->>IDC: sso GetRoleCredentials (token + prod account + role)
        IDC-->>AV: role credentials, 1-12 h
        AV->>KC: cache them
    end
    AV-->>CLI: credentials as JSON
    CLI->>S3: signed ListBuckets request
```

- Prod needs no prompt: one login covers every role assigned to you. A typo in `--profile` is prod access.
- `asp <profile>` (oh-my-zsh) is fine, it only sets `AWS_PROFILE`. Avoid `asp <profile> login`: it runs
  `aws sso login`. The first command that needs credentials opens the browser anyway.

## Profile layout

The CLI checks `sso_*` before `credential_process`, so a profile with `sso_*` keys makes it use its own
`~/.aws/sso` cache. Keep `sso_*` only on `-sso` profiles (aws-vault reads them); tools use a twin with
`credential_process`:

```ini
[sso-session acme]
sso_start_url = https://acme.awsapps.com/start
sso_region = eu-west-1
sso_registration_scopes = sso:account:access   # refresh token: fewer browser logins

[profile acme-dev-sso]                         # aws-vault only
sso_session = acme
sso_account_id = 111111111111
sso_role_name = Developer
region = eu-west-1

[profile acme-dev]                             # aws CLI / SDKs / CDK / terraform
credential_process = aws-vault export --format=json acme-dev-sso
region = eu-west-1
```

Role chaining: `source_profile = acme-dev-sso` + `role_arn` on a `-sso` profile (it needs `role_arn`, or you
get the source role's credentials), plus a `credential_process` twin.

## Usage

**Default: use the tools as before**, with the twin profile: `aws --profile acme-dev ...` or
`AWS_PROFILE=acme-dev cdk deploy` (`asp acme-dev` works too). The tool calls aws-vault itself when it needs
credentials, so nothing changes in your habits and nothing needs wrapping.

**`awx <profile>-sso -- <cmd>`** (alias for `aws-vault exec`) is the exception. It hands one command its credentials
as environment variables. Use the `-sso` profile, not the twin (the twin would call aws-vault a second time).

| | `aws --profile <twin>` (default) | `awx <profile>-sso -- cmd` |
|---|---|---|
| Credentials arrive | fetched on demand | env variables in that process |
| Refresh | automatic | none after ~1 h (`--server` adds refresh) |
| Works with | anything that reads AWS profiles: CLI, CDK, terraform, SDKs, IDEs | any program, even ones that ignore profiles |
| Credentials left in env | no | yes, for the command and its children |

Reach for `awx` when a tool ignores profiles, to start a subshell with credentials, or to hand an agent only a narrow
role: `awx --server acme-agent-sso -- claude`.

Other commands:
- `aws-vault login -a <profile>-sso`: open the AWS console in the browser
- `aws-vault list`: profiles and their cached sessions
- `aws-vault clear [profile]`: drop cached sessions (also drops the login)

## Per-project setups

For project specific configurations, consider using `AWS_CONFIG_FILE` and `AWS_VAULT_KEYCHAIN_NAME` to swap
between use cases (e.g. via a project `mise.toml` or `.envrc`):

```
AWS_CONFIG_FILE=~/work/acme/aws-config
AWS_VAULT_KEYCHAIN_NAME=aws-vault-acme
```

Optional: `AWS_VAULT_BIOMETRICS=true` (Touch ID to unlock the Keychain).
`AWS_VAULT_PARALLEL_SAFE=true` is already set in `.zshrc` (otherwise parallel CDK/terraform calls open one browser
tab each). All settings: [aws-vault docs](https://byteness.github.io/aws-vault/docs/config/#environment-variables).

### fnox

Idea, not tried: [fnox](https://fnox.jdx.dev) per project (via `mise.toml` + `fnox.toml`). Its `aws-sts` lease
assumes a role using the twin profile (so aws-vault underneath):

```toml
# fnox.toml
[leases.aws]
type = "aws-sts"
region = "eu-central-1"
role_arn = "arn:aws:iam::111111111111:role/AgentReadOnly"
profile = "acme-dev"    # only used to call STS: the twin, so aws-vault
duration = "1h"
```

`fnox exec -- <agent>` mints `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` and `AWS_SESSION_TOKEN` for
`AgentReadOnly`, as plain env variables with no refresh. It does **not** set `AWS_PROFILE` or `AWS_REGION`
(set the region yourself). Use the `profile` field instead of `AWS_PROFILE=...` so the agent doesn't inherit
the admin profile name. Its proxy can't carry AWS credentials.

## Verified (2026-11-27, aws-vault 7.19.0, aws-cli 2.42.4)

- Login via `awx`: tokens land in the Keychain, nothing in `~/.aws/sso`.
- `aws --profile <profile>` works; `aws --profile <profile>-sso` fails ("Token ... does not exist"), so the CLI
  never uses its own SSO cache. (The twin pattern is not in the aws-vault docs; these checks confirm it.)
- `~/.aws/cli/cache/session.db` is CLI metadata, not credentials. JSON files there would be.
