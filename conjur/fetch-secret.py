#!/usr/bin/env python3
import base64, json, os, urllib.parse, urllib.request
import boto3
from botocore.auth import SigV4Auth
from botocore.awsrequest import AWSRequest

CONJUR_URL = os.environ.get("CONJUR_URL", "http://iiq-conjur:80")
ACCOUNT = os.environ.get("CONJUR_ACCOUNT", "myConjurAccount")
SERVICE_ID = os.environ.get("CONJUR_AUTHN_SERVICE", "aws-demo")
HOST_ID = os.environ.get("CONJUR_HOST_ID", "host/iiq/835930218752/iiq-90-demo-ec2-role")
SECRET_ID = os.environ.get("CONJUR_SECRET_ID", "iiq/db/password")
AWS_REGION = os.environ.get("AWS_REGION", "us-east-2")

# 1. Sign an AWS STS GetCallerIdentity request using the EC2 IAM Instance Profile
session = boto3.Session(region_name=AWS_REGION)
creds = session.get_credentials().get_frozen_credentials()
sts_url = f"https://sts.{AWS_REGION}about:sanitized"
aws_req = AWSRequest(method="GET", url=sts_url, headers={"Host": f"sts.{AWS_REGION}.amazonaws.com"})
SigV4Auth(creds, "sts", AWS_REGION).add_auth(aws_req)

signed_headers = json.dumps(dict(aws_req.headers))

# 2. Exchange signed AWS STS headers for a short-lived CyberArk Conjur access token
encoded_host = urllib.parse.quote(HOST_ID, safe="")
authn_url = f"{CONJUR_URL}/authn-iam/{SERVICE_ID}/{ACCOUNT}/{encoded_host}/authenticate"
req = urllib.request.Request(authn_url, data=signed_headers.encode("utf-8"), method="POST")
with urllib.request.urlopen(req) as resp:
    token_raw = resp.read()

b64_token = base64.b64encode(token_raw).decode("utf-8")

# 3. Fetch the secret from Conjur using the short-lived token
encoded_secret = urllib.parse.quote(SECRET_ID, safe="")
secret_url = f"{CONJUR_URL}/secrets/{ACCOUNT}/variable/{encoded_secret}"
secret_req = urllib.request.Request(secret_url, headers={"Authorization": f'Token token="{b64_token}"'})
with urllib.request.urlopen(secret_req) as resp:
    print(resp.read().decode("utf-8"), end="")
