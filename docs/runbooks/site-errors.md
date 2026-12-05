# The site returns 503, 404, or does not answer

```bash
URL=$(terraform -chdir=envs/$ENV output -raw url)   # after `make init ENV=$ENV`
curl -sv "$URL/health" -o /dev/null 2>&1 | grep -E '^< HTTP|Could not|timed out'
```

## 404 "Not found" (plain text)

The request reached the load balancer and matched no service's rule. That is
the listener's default action doing its job.

- Wrong path or hostname? Compare the request with the service's
  `path_patterns` / `host_headers` in `envs/$ENV/environment.auto.tfvars`.
  If both are set, a request must match both.
- With `host_headers`, a request to the load balancer's own DNS name will not
  match. Test with the header: `curl -H 'Host: app.example.com' "$URL/health"`.
- Is the service deployed at all? `make output ENV=$ENV` lists what runs.

A JSON 404 comes from the application, not the load balancer.

## 503 Service Temporarily Unavailable

A rule matched, but its target group has no healthy targets.

```bash
TG=$(aws elbv2 describe-target-groups \
  --query "TargetGroups[?starts_with(TargetGroupName, 'hbsvc')].TargetGroupArn | [0]" --output text)
aws elbv2 describe-target-health --target-group-arn "$TG" \
  --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State,TargetHealth.Reason]' --output table
```

| Result | Meaning | Next |
|---|---|---|
| no rows | no tasks are registered | the service has no running tasks: [deploy-failed.md](deploy-failed.md), "after several minutes" |
| `unhealthy`, `Target.ResponseCodeMismatch` | the app answers, but not `200`, on the health path | check `health_check_path`; read the app logs |
| `unhealthy`, `Target.Timeout` | the load balancer cannot reach the task | the task's port must equal `port` in the manifest; the security group rules are generated from it |
| `initial` | still starting | wait 30 seconds |
| `draining` | a deployment is replacing tasks | wait for it to finish |

## 502 Bad Gateway

The task accepted the connection and then closed it or sent something that
was not HTTP: usually a crash mid-request. Read the logs:
`aws logs tail /ecs/platform-stack-$ENV/hbsvc --since 15m`.

## Connection timed out / refused

The load balancer itself is unreachable.

- Does it exist? At night dev does not: the TTL workflow destroys it.
  `aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerName'`
- Is your address allowed? Check `alb_ingress_cidrs` for the environment.
- Using `https://` without a certificate configured? Port 443 is only open
  when `certificate_domain` is set.

## Certificate warning in the browser

The certificate does not cover the name you used. The load balancer's own
`*.elb.amazonaws.com` name never matches your certificate: use your domain,
and check the CNAME points at the `alb_dns_name` output.

## Verify

`curl -s "$URL/health"` returns `{"status":"ok"}`.
