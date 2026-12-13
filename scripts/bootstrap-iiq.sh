#!/bin/bash
set -euo pipefail

AWS_REGION="${aws_region}"
S3_BUCKET="${s3_bucket}"
DB_PASS="${db_password}"
BASE_DIR="/opt/sailpoint"

exec > >(tee /var/log/iiq-bootstrap.log | logger -t iiq-bootstrap -s 2>/dev/console) 2>&1

echo "[1/6] Installing Docker, AWS CLI, and unzip..."
apt-get update -y
apt-get install -y docker.io docker-compose-v2 unzip
systemctl enable --now docker
snap install aws-cli --classic

echo "[2/6] Pulling IdentityIQ 9.0 artifacts and PostgreSQL JDBC driver from S3..."
mkdir -p "$BASE_DIR/webapp" "$BASE_DIR/shared"
aws s3 cp "s3://$${S3_BUCKET}/identityiq.war" "/tmp/identityiq.war" --region "$AWS_REGION"
aws s3 cp "s3://$${S3_BUCKET}/docker-compose.demo.yml" "$BASE_DIR/docker-compose.demo.yml" --region "$AWS_REGION"

unzip -q /tmp/identityiq.war -d "$BASE_DIR/webapp"
rm -f /tmp/identityiq.war
aws s3 cp "s3://$${S3_BUCKET}/postgresql-42.7.4.jar" "$BASE_DIR/webapp/WEB-INF/lib/postgresql-42.7.4.jar" --region "$AWS_REGION"
chmod +x "$BASE_DIR/webapp/WEB-INF/bin/iiq"

echo "[3/6] Configuring iiq.properties for PostgreSQL 17 (Main + Access History)..."
IIQ_PROPS="$BASE_DIR/webapp/WEB-INF/classes/iiq.properties"
sed -i 's/^dataSource\./#dataSource./g' "$IIQ_PROPS"
sed -i 's/^sessionFactory\.hibernateProperties\.hibernate\.dialect/#sessionFactory.hibernateProperties.hibernate.dialect/g' "$IIQ_PROPS"
sed -i 's/^dataSourceAccessHistory\./#dataSourceAccessHistory./g' "$IIQ_PROPS"
sed -i 's/^sessionFactoryAccessHistory\.hibernateProperties\.hibernate\.dialect/#sessionFactoryAccessHistory.hibernateProperties.hibernate.dialect/g' "$IIQ_PROPS"

cat <<EOP >> "$IIQ_PROPS"

# --- Auto-Generated IIQ 9.0 PostgreSQL Configuration ---
dataSource.driverClassName=org.postgresql.Driver
dataSource.url=jdbc:postgresql://iiq-postgres:5432/identityiq
dataSource.username=identityiq
dataSource.password=identityiq
sessionFactory.hibernateProperties.hibernate.dialect=org.hibernate.dialect.PostgreSQLDialect

dataSourceAccessHistory.driverClassName=org.postgresql.Driver
dataSourceAccessHistory.url=jdbc:postgresql://iiq-postgres:5432/identityiqah
dataSourceAccessHistory.username=identityiqah
dataSourceAccessHistory.password=identityiqah
sessionFactoryAccessHistory.hibernateProperties.hibernate.dialect=org.hibernate.dialect.PostgreSQLDialect
EOP

echo "[4/6] Starting PostgreSQL 17 and importing IIQ 9.0 DDL schemas..."
cat <<EOE > "$BASE_DIR/.env"
POSTGRES_USER=postgres
POSTGRES_PASSWORD=$${DB_PASS}
POSTGRES_DB=postgres
EOE

cd "$BASE_DIR"
docker compose -f docker-compose.demo.yml up -d iiq-postgres

until docker exec iiq-postgres pg_isready -U postgres; do
  sleep 3
done

MAIN_DDL=$(find "$BASE_DIR/webapp/WEB-INF/database" -name "create_identityiq_tables-*.postgresql" | head -n 1)
docker exec -i iiq-postgres psql -U postgres -d postgres < "$MAIN_DDL"

AH_DDL=$(find "$BASE_DIR/webapp/WEB-INF/database" -name "*ah*tables*.postgresql" -o -name "*access*history*.postgresql" | head -n 1)
if [ -n "$AH_DDL" ]; then
  docker exec -i iiq-postgres psql -U postgres -d postgres < "$AH_DDL"
fi

echo "[5/6] Importing init.xml and init-lcm.xml via IIQ Console..."
docker compose -f docker-compose.demo.yml up -d iiq-ui
sleep 15

docker exec -i iiq-ui /usr/local/tomcat/webapps/identityiq/WEB-INF/bin/iiq console << 'EOC'
import init.xml
import init-lcm.xml
quit
EOC

echo "[6/6] Launching separated UI and Task Tomcat 10.1 containers..."
docker compose -f docker-compose.demo.yml up -d
docker restart iiq-ui iiq-task
echo "IdentityIQ 9.0 bootstrap complete!"
