#!/usr/bin/env bash
set -e

CODE_ARTIFACT_BUCKET="code-artifact-bucket-studio-essencia"

JOBS_DIR="$(cd "$(dirname "$0")" && pwd)/glue-jobs"
REGION="${AWS_REGION:-us-east-1}"
ARTIFACT_VERSION="${LAMBDA_ARTIFACT_VERSION:-$(date -u +%Y%m%d%H%M%S)}"
NO_SHOW_ZIP="$(mktemp --suffix=.zip)"
SQL_ZIP="$(mktemp --suffix=.zip)"
SQL_PACKAGE_DIR="$(mktemp -d)"
trap 'rm -f "$NO_SHOW_ZIP" "$SQL_ZIP"; rm -rf "$SQL_PACKAGE_DIR"' EXIT

NO_SHOW_SOURCE="$(dirname "$0")/../aws-lambda-dados-no-show/lambda-py/lambda_function/lambda_function.py"
SQL_LAMBDA_DIR="$(dirname "$0")/../aws-lambda-dados-sql/lambda-py"
SQL_SOURCE="$SQL_LAMBDA_DIR/lambda_function/lambda_function.py"

python -m pip install --disable-pip-version-check \
  --target "$SQL_PACKAGE_DIR" \
  "PyMySQL>=1.1,<2"
cp "$SQL_SOURCE" "$SQL_PACKAGE_DIR/lambda_function.py"
python -c "import os, sys, zipfile; root, archive = sys.argv[1:]; z = zipfile.ZipFile(archive, 'w', zipfile.ZIP_DEFLATED); [z.write(os.path.join(folder, name), os.path.relpath(os.path.join(folder, name), root)) for folder, _, names in os.walk(root) for name in names]; z.close()" \
  "$SQL_PACKAGE_DIR" "$SQL_ZIP"
python -c "import sys, zipfile; names = zipfile.ZipFile(sys.argv[1]).namelist(); assert 'lambda_function.py' in names, 'lambda_function.py não está na raiz do pacote SQL'" \
  "$SQL_ZIP"
python -c "import sys, zipfile; zipfile.ZipFile(sys.argv[2], 'w', zipfile.ZIP_DEFLATED).write(sys.argv[1], 'lambda_function.py')" \
  "$NO_SHOW_SOURCE" "$NO_SHOW_ZIP"

aws --region "$REGION" sts get-caller-identity
aws --region "$REGION" s3 cp "$JOBS_DIR/etl_unir_fontes.py" \
  "s3://$CODE_ARTIFACT_BUCKET/etl_unir_fontes.py"
aws --region "$REGION" s3 cp "$JOBS_DIR/etl_calculo_no_show.py" \
  "s3://$CODE_ARTIFACT_BUCKET/etl_calculo_no_show.py"
aws --region "$REGION" s3 cp "$JOBS_DIR/etl_dashboard_silver.py" \
  "s3://$CODE_ARTIFACT_BUCKET/etl_dashboard_silver.py"
aws --region "$REGION" s3 cp "$JOBS_DIR/etl_dashboard_gold.py" \
  "s3://$CODE_ARTIFACT_BUCKET/etl_dashboard_gold.py"
aws --region "$REGION" s3 cp \
  "$(dirname "$0")/dashboard-data.schema.json" \
  "s3://$CODE_ARTIFACT_BUCKET/dashboard-data.schema.json"
aws --region "$REGION" s3 cp \
  "$SQL_SOURCE" \
  "s3://$CODE_ARTIFACT_BUCKET/sql/ingestao_sql_s3.py"

aws --region "$REGION" s3 cp "$NO_SHOW_ZIP" \
  "s3://$CODE_ARTIFACT_BUCKET/lambda/no-show/lambda_function.zip"
aws --region "$REGION" s3 cp "$SQL_ZIP" \
  "s3://$CODE_ARTIFACT_BUCKET/lambda/sql/lambda_function.zip"
NO_SHOW_VERSIONED_KEY="lambda/no-show/releases/$ARTIFACT_VERSION/lambda_function.zip"
SQL_VERSIONED_KEY="lambda/sql/releases/$ARTIFACT_VERSION/lambda_function.zip"
aws --region "$REGION" s3 cp "$NO_SHOW_ZIP" \
  "s3://$CODE_ARTIFACT_BUCKET/$NO_SHOW_VERSIONED_KEY"
aws --region "$REGION" s3 cp "$SQL_ZIP" \
  "s3://$CODE_ARTIFACT_BUCKET/$SQL_VERSIONED_KEY"

echo "ZIPs publicados. Para atualizar o stack CloudFormation, use estas chaves:"
echo "NoShowLambdaCodeS3Key=$NO_SHOW_VERSIONED_KEY"
echo "SqlLambdaCodeS3Key=$SQL_VERSIONED_KEY"
