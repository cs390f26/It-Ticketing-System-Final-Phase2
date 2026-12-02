# Deploy

gunicorn runs on EC2 instances behind an Application Load Balancer. PostgreSQL 15 runs on one private RDS instance. The Flask process loads the database password from Secrets Manager. The pages are files in an S3 website bucket, described in [Deploy the pages](deploy-s3.md). Local development still uses PostgreSQL on `127.0.0.1` and does not use Secrets Manager. See [Development setup](development.md).

`deploy/cloudformation.yaml` creates the load balancer, the Auto Scaling group, the database, and the secret. `deploy/userdata.sh` installs the app on each instance. It does not install a PostgreSQL server.


## What the stack creates

* An internet-facing load balancer. It accepts HTTP on port 80 and forwards to the target group. The target group health check is `GET /health`.
* An Auto Scaling group of 1 to 3 `t3.micro` instances. Amazon Linux 2023, key pair `vockey`, instance profile `LabInstanceProfile`. Port 80 on an instance is open only to the load balancer. Port 22 is open for SSH.
* A Secrets Manager secret named `it-ticket-db`. CloudFormation generates the password during the deploy. The template does not contain it.
* A private PostgreSQL 15 RDS instance, `db.t3.micro`, single-AZ. The master user and database name are both `tickets`. Its security group allows TCP 5432 only from the API instance security group.

The launch template exports `POSTGRES_HOST`, `POSTGRES_SECRET_ID`, and `AWS_REGION`, then downloads `deploy/userdata.sh` from GitHub `main` and runs it. Push before you deploy. An instance clones whatever is on `main` at boot.


## What userdata.sh does

Cloud-init runs the script once, as root, on first boot. The steps are:

1. Require `POSTGRES_HOST`, `POSTGRES_SECRET_ID`, and `AWS_REGION`. The script exits if any of them is missing. It does not read or write the password.
2. Install `python3.12`, `python3.12-pip`, `git`, and the `postgresql15` client with `yum`. The client supplies `libpq`, which psycopg loads. The PostgreSQL server package is not installed.
3. Clone `https://github.com/cs390f26/It-Ticketing-System-Final-Phase2.git` into `/home/ec2-user/it-ticket-system-monolith`.
4. Create a virtualenv and install `requirements.txt` plus this project (`pip install -e .`).
5. Give the app directory to `ec2-user`.
6. Write `.env` with mode 600. It holds the RDS endpoint, the secret id, the region, and the database user and name. It does not hold the password.
7. Let `ec2-user` bind port 80. Install `deploy/it-ticket-system.service`, which starts after `network-online.target` and does not wait for a local database. gunicorn uses one worker and calls `tickets.app:launch()`.
8. Request `http://127.0.0.1/health`. `launch()` calls Secrets Manager with `LabInstanceProfile`, connects to RDS, and creates the tables. When the database is empty it loads `data/sample_data.json`.

`set -euo pipefail` at the top stops the script at the first failed command.


## Launch

Use an AWS Academy Learner Lab session that is started, in `us-east-1`. The AWS CLI in that session must be using the lab credentials. The stack name is `it-ticket-lb`. Each new lab has a new VPC, so do not reuse an old load balancer hostname.

`deploy/create-stack.sh` looks up the default VPC and the default subnets in `us-east-1a` and `us-east-1b`, prints those ids, creates the stack, and waits until it is ready. RDS takes several minutes. The script then prints that the stack is `CREATE_COMPLETE`.

```bash
./deploy/create-stack.sh
```

`deploy/check-api.sh` prints the load balancer hostname and requests `/health`. `{"status":"ok"}` means that instance loaded the secret and queried RDS. The RDS hostname is private. It is not a page you can open.

```bash
./deploy/check-api.sh
```

The pages are a separate bucket. See [Deploy the pages](deploy-s3.md).


## Delete

`deploy/delete-stack.sh` deletes the stack and waits. The database is the slow part, usually several minutes after the load balancer is already gone. Pass the pages bucket name to delete that bucket too. Omit it to leave the bucket.

```bash
./deploy/delete-stack.sh
./deploy/delete-stack.sh BUCKET
```


## If it does not come up

SSH to an instance with `vockey` and read the script output:

```bash
sudo cat /var/log/cloud-init-output.log
```

Checks on the instance:

* `systemctl status it-ticket-system` — gunicorn status
* `curl -s http://localhost/health` — the app and RDS
* `sudo journalctl -u it-ticket-system -f` — gunicorn logs
* `sudo systemctl restart it-ticket-system` — restart after a code or config change

`.env` should contain `POSTGRES_HOST` set to the RDS endpoint and `POSTGRES_SECRET_ID`. It should not contain `POSTGRES_PASSWORD`. There is no local PostgreSQL service to restart.
