# Deploy the pages

The API does not serve the pages. They are files in `ui/`, uploaded to a website bucket. The load balancer, the EC2 instances, and RDS stay as described in [Deploy](deploy.md). Creating this bucket does not change that stack, and uploading pages does not restart the API.

`ui/config.js` sets `DEPLOY_URL`. Replace `YOUR_DNS_NAME` with the load balancer hostname. Leave `http://` in place. That address is the API, not the bucket. A page opened from `127.0.0.1` or `localhost` still calls `http://127.0.0.1:5001`, so the same file works on your laptop.

## Create the bucket

Use a started AWS Academy Learner Lab session, in `us-east-1`. Pick a bucket name that is not already taken. `it-ticket-pages-` plus your name is a reasonable choice. The commands below call that name `BUCKET`.

```bash
aws s3 mb s3://BUCKET --region us-east-1
aws s3api put-public-access-block --bucket BUCKET --public-access-block-configuration \
  BlockPublicAcls=false,IgnorePublicAcls=false,BlockPublicPolicy=false,RestrictPublicBuckets=false
aws s3api put-bucket-policy --bucket BUCKET --policy '{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": "*",
    "Action": "s3:GetObject",
    "Resource": "arn:aws:s3:::BUCKET/*"
  }]
}'
aws s3 website s3://BUCKET --index-document index.html
```

The public read is what lets a browser open the pages. The bucket does not need permission to call the API. The pages call the load balancer from the browser, and the API already allows any origin.

## Upload

From the project root, after `DEPLOY_URL` is set:

```bash
aws s3 sync ui/ s3://BUCKET --region us-east-1 --delete
```

Open `http://BUCKET.s3-website-us-east-1.amazonaws.com/`. Run the same command after you change a page.
