#!/bin/bash
set -euo pipefail

AWS_REGION="${aws_region}"
S3_BUCKET="${s3_bucket}"
DB_PASS="${db_password}"
BASE_DIR="/opt/sailpoint"

exec > >(tee /var/log/iiq-bootstrap.log | logger -t iiq-bootstrap -s 2>/dev/console) 2>&1

echo "[1/7] Installing Docker, AWS CLI, Python boto3, and unzip..."
apt-get update -y
apt-get install -y docker.io docker-compose-v2 unzip python3-boto3 curl
systemctl enable --now docker
snap install aws-cli --classic

echo "[2/7] Pulling IdentityIQ 9.0 & CyberArk Conjur artifacts from S3..."
mkdir -p "$BASE_DIR/webapp" "$BASE_DIR/shared" "$BASE_DIR/conjur"
aws s3 cp "s3://$${S3_BUCKET}/identityiq.war" "/tmp/identityiq.war" --region "$AWS_REGION"
aws s3 cp "s3://$${S3_BUCKET}/docker-compose.demo.yml" "$BASE_DIR/docker-compose.demo.yml" --region "$AWS_REGION"
aws s3 cp "s3://$${S3_BUCKET}/conjur/policy.yml" "$BASE_DIR/conjur/policy.yml" --region "$AWS_REGION"
aws s3 cp "s3://$${S3_BUCKET}/conjur/fetch-secret.py" "$BASE_DIR/conjur/fetch-secret.py" --region "$AWS_REGION"
chmod +x "$BASE_DIR/conjur/fetch-secret.py"

unzip -q /tmp/identityiq.war -d "$BASE_DIR/webapp"
rm -f /tmp/identityiq.war
aws s3 cp "s3://$${S3_BUCKET}/postgresql-42.7.4.jar" "$BASE_DIR/webapp/WEB-INF/lib/postgresql-42.7.4.jar" --region "$AWS_REGION"
chmod +x "$BASE_DIR/webapp/WEB-INF/bin/iiq"

echo "[3/7] Starting PostgreSQL 17 and creating 'conjur' & 'identityiq' databases..."
CONJUR_DATA_KEY=$(docker run --rm cyberark/conjur:latest data-key generate)
cat <<EOE > "$BASE_DIR/.env"
POSTGRES_USER=postgres
POSTGRES_PASSWORD=$${DB_PASS}
POSTGRES_DB=postgres
CONJUR_DATA_KEY=$${CONJUR_DATA_KEY}
EOE

cd "$BASE_DIR"
docker compose -f docker-compose.demo.yml up -d iiq-postgres
until docker exec iiq-postgres pg_isready -U postgres; do sleep 3; done

docker exec -i iiq-postgres psql -U postgres -d postgres -c "CREATE DATABASE conjur;" || true

MAIN_DDL=$(find "$BASE_DIR/webapp/WEB-INF/database" -name "create_identityiq_tables-*.postgresql" | head -n 1)
docker exec -i iiq-postgres psql -U postgres -d postgres  "$IIQ_PROPS"

# --- Auto-Generated IIQ 9.0 PostgreSQL Configuration (Secret via CyberArk Conjur) ---
dataSource.driverClassName=org.postgresql.Driver
dataSource.url=jdbc:postgresql://iiq-postgres:5432/identityiq
dataSource.username=identityiq
dataSource.password=$${FETCHED_DB_PASS}
sessionFactory.hibernateProperties.hibernate.dialect=org.hibernate.dialect.PostgreSQLDialect

dataSourceAccessHistory.driverClassName=org.postgresql.Driver
dataSourceAccessHistory.url=jdbc:postgresql://iiq-postgres:5432/identityiqah
dataSourceAccessHistory.username=identityiqah
dataSourceAccessHistory.password=$${FETCHED_DB_PASS}
sessionFactoryAccessHistory.hibernateProperties.hibernate.dialect=org.hibernate.dialect.PostgreSQLDialect
EOP

echo "[7/7] Importing init.xml + init-lcm.xml and starting UI/Task Tomcat 10.1 nodes..."
docker compose -f docker-compose.demo.yml up -d iiq-ui
sleep 15

docker exec -i iiq-ui /usr/local/tomcat/webapps/identityiq/WEB-INF/bin/iiq console << 'EOC'
import init.xml
import init-lcm.xml
quit
EOC

docker compose -f docker-compose.demo.yml up -d
docker restart iiq-ui iiq-task
echo "IdentityIQ 9.0 + CyberArk Conjur bootstrap complete!"
