# Deploy the pages

The API does not serve the pages. They are files in `ui/`, uploaded to a website bucket. The load balancer, the EC2 instances, and RDS stay as described in [Deploy](deploy.md). Creating this bucket does not change that stack, and uploading pages does not restart the API.

`ui/config.js` sets `DEPLOY_URL`. That address is the API, not the bucket. A page opened from `127.0.0.1` or `localhost` still calls `http://127.0.0.1:5001`, so the same file works on your laptop.

## Upload

Use a started AWS Academy Learner Lab session, in `us-east-1`, after [the API stack](deploy.md) is up. Pick a bucket name that is not already taken. `it-ticket-pages-` plus your name is a reasonable choice. S3 names are global, so the suffix is only there to make the name unique.

`deploy/publish-pages.sh` reads the load balancer hostname from the stack, writes `http://` plus that hostname into `DEPLOY_URL`, creates the public website bucket if it does not exist, and uploads `ui/`. Running it again updates the pages.

```bash
./deploy/publish-pages.sh BUCKET
```

The script prints `http://BUCKET.s3-website-us-east-1.amazonaws.com/`. Open that address.

The public read is what lets a browser open the pages. The bucket does not need permission to call the API. The pages call the load balancer from the browser, and the API already allows any origin.

`deploy/delete-stack.sh BUCKET` removes this bucket when it removes the API stack. See [Deploy](deploy.md).
