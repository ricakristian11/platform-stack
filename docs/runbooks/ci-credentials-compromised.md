# CI credentials may be compromised

Use this if a workflow did something you did not ask for, a third-party
action you use is reported as compromised, or an unexpected change appears
in AWS made by a `platform-stack-github-*` role.

There are no long-lived keys to rotate. The questions are: who can still
become those roles, and what did they do.

## 1. Stop new access (seconds)

```bash
gh variable set AWS_ENABLED --body false
```

Every workflow checks this before asking AWS for credentials. Cancel
anything still running:

```bash
gh run list --status in_progress --json databaseId --jq '.[].databaseId' | xargs -r -n1 gh run cancel
```

## 2. End sessions that already exist (a minute)

A role session is valid for up to an hour after it was issued. Revoke
everything issued before now, for each role (IAM console → the role →
Revoke sessions), or deny all access outright with your own credentials:

```bash
for r in plan apply push; do
  aws iam put-role-policy --role-name platform-stack-github-$r --policy-name emergency-deny \
    --policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Deny","Action":"*","Resource":"*"}]}'
done
```

(`make bootstrap-apply` removes it again: the bootstrap layer deletes any
inline policy on a CI role that is not in the code.)

## 3. Find out what happened

```bash
# Every time a CI role was assumed: when, which role, which workflow run, which token subject
aws cloudtrail lookup-events --max-results 50 \
  --lookup-attributes AttributeKey=EventName,AttributeValue=AssumeRoleWithWebIdentity \
  --output json |
  jq -r '.Events[].CloudTrailEvent | fromjson
         | [.eventTime, .requestParameters.roleArn, .requestParameters.roleSessionName, .userIdentity.userName]
         | @tsv'

# Everything one of those sessions did
aws cloudtrail lookup-events --max-results 50 \
  --lookup-attributes AttributeKey=Username,AttributeValue='gha-<run id>-<attempt>' \
  --query 'Events[].[EventTime,EventName,EventSource]' --output table
```

Sessions are named `gha-<run id>-<attempt>`, so each one maps to a workflow
run, and the token subject shows the branch or environment it came from.
Then, on GitHub: the Actions run list (unexpected runs, runs on
unexpected branches), the repository's audit log, recent pushes to `main`
and changes under `.github/`.

What each role could have done, at most:

| Role | Worst case |
|---|---|
| plan | Read the configuration of the project's resources and the environments' state. No secret values, no writes. |
| push | Publish a new image tag. Existing tags are immutable, and environments deploy by digest, so running services are unaffected. |
| apply | Change or destroy the environments. Not IAM beyond bounded task roles, not the bootstrap layer, not other regions. |

## 4. Clean up

- Compare each environment with the code: `make plan ENV=dev`, `make plan ENV=prod`.
- Compare the bootstrap layer with the code: `make bootstrap-plan`.
- List image tags and delete any you did not publish.
- Rotate every generated secret ([secrets.md](secrets.md)), and rotate
  anything else a running container could read.
- If a third-party action was the cause, update its pinned SHA to a known
  good release, or remove it.

## 5. Turn it back on

```bash
make bootstrap-apply                       # removes the emergency deny
gh variable set AWS_ENABLED --body true
```

Then write it up in [docs/postmortems](../postmortems).

## If your own AWS credentials are the ones exposed

That is a bigger problem than CI: those are administrator credentials.
Deactivate the access key or end the SSO session first, then follow AWS's
guidance for a compromised account, and review CloudTrail for the whole
account.
