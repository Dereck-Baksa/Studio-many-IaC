#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

CONFIG_FILE=/etc/studio-many-backup.conf
BACKUP_ROOT=/var/backups/studio-many
STATE_DIR=/var/lib/studio-many-backup
STATE_FILE=$STATE_DIR/rabbitmq.snar
LOCK_FILE=/run/lock/studio-many-backup.lock
MYSQL_SERVICE=essencia_mysql
RABBIT_SERVICE=essencia_rabbitmq
MYSQL_CONFIG_PATH=/tmp/studio-many-mysql.cnf
S3_PREFIX=studio-many

BUCKET=
AWS_REGION=
MYSQL_CONTAINER=
RABBIT_CONTAINER=
MYSQL_CONFIG_INSTALLED=0
RABBIT_STOPPED=0
RABBIT_TEMP_PATH=
WORKDIR=

log() {
    printf '%s %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*"
}

fail() {
    log "ERROR: $*"
    exit 1
}

container_id() {
    docker ps  --filter "label=com.docker.swarm.service.name=$1"  --format '{{.ID}}' |
        sed -n '1p'
}

wait_for_rabbit() {
    local deadline=$((SECONDS + 300))
    local current
    while (( SECONDS < deadline )); do
        if ! current=$(container_id "$RABBIT_SERVICE"); then
            return 1
        fi
        if [[ -n $current ]] &&
            docker exec "$current" rabbitmq-diagnostics -q ping >/dev/null 2>&1; then
            RABBIT_CONTAINER=$current
            return 0
        fi
        sleep 5
    done
    return 1
}

cleanup() {
    local status=$?
    trap - EXIT

    if (( RABBIT_STOPPED )); then
        log "Iniciando RabbitMQ durante a limpeza"
        if docker service scale "$RABBIT_SERVICE=1" >/dev/null && wait_for_rabbit; then
            RABBIT_STOPPED=0
        else
            log "ERROR: RabbitMQ nao voltou a responder durante a limpeza"
            status=1
        fi
    fi

    if [[ -n $RABBIT_TEMP_PATH && -n $RABBIT_CONTAINER ]]; then
        if docker exec "$RABBIT_CONTAINER" rm -f "$RABBIT_TEMP_PATH"; then
            RABBIT_TEMP_PATH=
        else
            log "ERROR: nao foi possivel remover definicoes temporarias do RabbitMQ"
            status=1
        fi
    fi

    if (( MYSQL_CONFIG_INSTALLED )); then
        if docker exec "$MYSQL_CONTAINER" rm -f "$MYSQL_CONFIG_PATH"; then
            MYSQL_CONFIG_INSTALLED=0
        else
            log "ERROR: nao foi possivel remover a configuracao temporaria do MySQL"
            status=1
        fi
    fi

    if [[ -n $WORKDIR && -d $WORKDIR ]]; then
        if ! rm -rf -- "$WORKDIR"; then
            log "ERROR: nao foi possivel remover arquivos temporarios em $WORKDIR"
            status=1
        fi
    fi
    exit "$status"
}

trap cleanup EXIT

[[ -r $CONFIG_FILE ]] || fail "Configuracao ausente: $CONFIG_FILE"
while IFS='=' read -r key value; do
    value=${value%$'\r'}
    case $key in
        bucket) BUCKET=$value ;;
        region) AWS_REGION=$value ;;
        '') ;;
        *) fail "Chave desconhecida em $CONFIG_FILE: $key" ;;
    esac
done < "$CONFIG_FILE"
[[ -n $BUCKET && -n $AWS_REGION ]] || fail "Bucket ou regiao ausente em $CONFIG_FILE"

for command_name in aws docker gzip sha256sum tar flock; do
    command -v "$command_name" >/dev/null 2>&1 ||
        fail "Comando necessario nao encontrado: $command_name"
done

mkdir -p "$BACKUP_ROOT" "$STATE_DIR" /run/lock
chmod 700 "$BACKUP_ROOT" "$STATE_DIR"
exec 9>"$LOCK_FILE"
if ! flock -n 9; then
    log "Ja existe um backup em execucao"
    exit 0
fi

MYSQL_CONTAINER=$(container_id "$MYSQL_SERVICE") ||
    fail "Nao foi possivel consultar o container MySQL"
RABBIT_CONTAINER=$(container_id "$RABBIT_SERVICE") ||
    fail "Nao foi possivel consultar o container RabbitMQ"
[[ -n $MYSQL_CONTAINER && -n $RABBIT_CONTAINER ]] ||
    fail "MySQL e RabbitMQ precisam estar em execucao no manager do backup"

if ! MYSQL_MOUNT=$(docker inspect --format  '{{range .Mounts}}{{if eq .Destination "/var/lib/mysql"}}{{.Source}}{{end}}{{end}}'  "$MYSQL_CONTAINER"); then
    fail "Nao foi possivel localizar o volume do MySQL"
fi
if ! RABBIT_MOUNT=$(docker inspect --format  '{{range .Mounts}}{{if eq .Destination "/var/lib/rabbitmq"}}{{.Source}}{{end}}{{end}}'  "$RABBIT_CONTAINER"); then
    fail "Nao foi possivel localizar o volume do RabbitMQ"
fi
[[ -d $MYSQL_MOUNT && -d $RABBIT_MOUNT ]] ||
    fail "Volumes persistentes nao estao acessiveis localmente"

if ! MYSQL_ENV=$(docker inspect --format  '{{range .Config.Env}}{{println .}}{{end}}' "$MYSQL_CONTAINER"); then
    fail "Nao foi possivel ler a configuracao do container MySQL"
fi
MYSQL_PASSWORD=$(printf '%s\n' "$MYSQL_ENV" |
    sed -n 's/^MYSQL_ROOT_PASSWORD=//p' | sed -n '1p')
unset MYSQL_ENV
[[ -n $MYSQL_PASSWORD ]] || fail "MYSQL_ROOT_PASSWORD nao foi encontrado"
case $MYSQL_PASSWORD in
    *$'\n'*|*$'\r'*) fail "MYSQL_ROOT_PASSWORD contem uma quebra de linha nao suportada" ;;
esac

if ! MYSQL_BYTES=$(du -sB1 -- "$MYSQL_MOUNT" | awk 'NR == 1 {print $1}'); then
    fail "Nao foi possivel calcular o tamanho do volume MySQL"
fi
if ! RABBIT_BYTES=$(du -sB1 -- "$RABBIT_MOUNT" | awk 'NR == 1 {print $1}'); then
    fail "Nao foi possivel calcular o tamanho do volume RabbitMQ"
fi
if ! FREE_BYTES=$(df -PB1 --output=avail "$BACKUP_ROOT" | awk 'END {print $1}'); then
    fail "Nao foi possivel verificar o espaco livre"
fi
[[ $MYSQL_BYTES =~ ^[0-9]+$ && $RABBIT_BYTES =~ ^[0-9]+$ && $FREE_BYTES =~ ^[0-9]+$ ]] ||
    fail "Nao foi possivel calcular o espaco necessario"
REQUIRED_BYTES=$((MYSQL_BYTES + RABBIT_BYTES + 536870912))
(( FREE_BYTES >= REQUIRED_BYTES )) ||
    fail "Espaco insuficiente: livre $FREE_BYTES bytes; necessario $REQUIRED_BYTES bytes"

WORKDIR=$(mktemp -d "$BACKUP_ROOT/run.XXXXXX")
DAILY_DIR=$WORKDIR/daily
mkdir -m 700 "$DAILY_DIR"
TIMESTAMP=$(date -u '+%Y%m%dT%H%M%SZ')
BACKUP_DATE=$(date -u '+%Y-%m-%d')
MYSQL_DUMP=$DAILY_DIR/mysql-$TIMESTAMP.sql.gz
MYSQL_CONFIG=$WORKDIR/mysql.cnf

MYSQL_PASSWORD_ESCAPED=$(printf '%s' "$MYSQL_PASSWORD" |
    sed 's/\\/\\\\/g; s/"/\\"/g')
unset MYSQL_PASSWORD
printf '[client]\nuser=root\npassword="%s"\n' "$MYSQL_PASSWORD_ESCAPED" > "$MYSQL_CONFIG"
unset MYSQL_PASSWORD_ESCAPED
chmod 600 "$MYSQL_CONFIG"
MYSQL_CONFIG_INSTALLED=1
docker cp "$MYSQL_CONFIG" "$MYSQL_CONTAINER:$MYSQL_CONFIG_PATH"
docker exec "$MYSQL_CONTAINER" chmod 600 "$MYSQL_CONFIG_PATH"

log "Criando dump completo do MySQL"
docker exec "$MYSQL_CONTAINER" mysqldump  --defaults-extra-file="$MYSQL_CONFIG_PATH"  --all-databases  --single-transaction  --quick  --source-data=2  --routines  --events  --triggers  --hex-blob |
    gzip -1 > "$MYSQL_DUMP"
gzip -t -- "$MYSQL_DUMP"

write_checksum() {
    local file=$1
    local directory name
    directory=$(dirname -- "$file")
    name=$(basename -- "$file")
    (cd "$directory" && sha256sum -- "$name" > "$name.sha256")
    (cd "$directory" && sha256sum --check --status "$name.sha256") ||
        fail "Falha na verificacao SHA-256 de $name"
}

sha256_file() {
    sha256sum -- "$1" | awk '{print $1}'
}

write_checksum "$MYSQL_DUMP"

BINLOG_LIST=$WORKDIR/mysql-binlogs.tsv
if ! docker exec "$MYSQL_CONTAINER" mysql  --defaults-extra-file="$MYSQL_CONFIG_PATH"  --user=root  --batch  --skip-column-names  --execute='FLUSH BINARY LOGS; SHOW BINARY LOGS' > "$BINLOG_LIST"; then
    fail "Nao foi possivel obter os binlogs do MySQL"
fi
BINLOG_ROWS=()
while IFS=$'\t' read -r name size _; do
    [[ -n $name ]] && BINLOG_ROWS+=("$name"$'\t'"$size")
done < "$BINLOG_LIST"
((${#BINLOG_ROWS[@]} > 0)) || fail "MySQL nao retornou a lista de binlogs"
BINLOG_DIR=$WORKDIR/binlogs
mkdir -m 700 "$BINLOG_DIR"
for index in "${!BINLOG_ROWS[@]}"; do
    if (( index == ${#BINLOG_ROWS[@]} - 1 )); then
        continue
    fi
    IFS=$'\t' read -r name size <<< "${BINLOG_ROWS[$index]}"
    [[ $name =~ ^mysql-bin\.[0-9]{6}$ && $size =~ ^[0-9]+$ ]] ||
        fail "Dados de binlog inesperados: $name"
    (( size > 0 )) || continue
    BINLOG_FILE=$MYSQL_MOUNT/$name
    [[ -f $BINLOG_FILE ]] || fail "Binlog fechado ausente: $BINLOG_FILE"
    [[ $(stat -c '%s' -- "$BINLOG_FILE") == "$size" ]] ||
        fail "Binlog fechado incompleto: $BINLOG_FILE"

    BINLOG_CHECKSUM=$(sha256_file "$BINLOG_FILE")
    S3_KEY=$S3_PREFIX/mysql/binlogs/$name
    ERROR_FILE=$WORKDIR/aws-error.txt
    if REMOTE_CHECKSUM=$(aws s3api head-object  --bucket "$BUCKET"  --key "$S3_KEY"  --query 'Metadata.sha256'  --output text  --region "$AWS_REGION" 2>"$ERROR_FILE"); then
        if [[ $REMOTE_CHECKSUM != "$BINLOG_CHECKSUM" ]]; then
            aws s3 cp "$BINLOG_FILE" "s3://$BUCKET/$S3_KEY"  --sse AES256  --metadata "sha256=$BINLOG_CHECKSUM"  --region "$AWS_REGION"
        fi
    elif grep -Eiq '404|NoSuchKey|Not Found' "$ERROR_FILE"; then
        aws s3 cp "$BINLOG_FILE" "s3://$BUCKET/$S3_KEY"  --sse AES256  --metadata "sha256=$BINLOG_CHECKSUM"  --region "$AWS_REGION"
    else
        log "ERROR: nao foi possivel consultar s3://$BUCKET/$S3_KEY: $(cat "$ERROR_FILE")"
        fail "Falha consultando o binlog remoto"
    fi

    printf '%s  %s\n' "$BINLOG_CHECKSUM" "$name" > "$BINLOG_DIR/$name.sha256"
    aws s3 cp "$BINLOG_DIR/$name.sha256" "s3://$BUCKET/$S3_KEY.sha256"  --sse AES256  --region "$AWS_REGION"
done

MYSQL_CONFIG_INSTALLED=0
if ! docker exec "$MYSQL_CONTAINER" rm -f "$MYSQL_CONFIG_PATH"; then
    MYSQL_CONFIG_INSTALLED=1
    fail "Nao foi possivel remover a configuracao temporaria do MySQL"
fi

RABBIT_DEFINITIONS=$DAILY_DIR/rabbitmq-definitions-$TIMESTAMP.json
RABBIT_TEMP_PATH=/tmp/studio-many-rabbitmq-definitions-$TIMESTAMP.json
docker exec "$RABBIT_CONTAINER" rabbitmqctl export_definitions "$RABBIT_TEMP_PATH"
if ! docker cp "$RABBIT_CONTAINER:$RABBIT_TEMP_PATH" "$RABBIT_DEFINITIONS"; then
    fail "Nao foi possivel copiar as definicoes do RabbitMQ"
fi
if ! docker exec "$RABBIT_CONTAINER" rm -f "$RABBIT_TEMP_PATH"; then
    fail "Nao foi possivel remover as definicoes temporarias do RabbitMQ"
fi
RABBIT_TEMP_PATH=
write_checksum "$RABBIT_DEFINITIONS"

RABBIT_TYPE=incremental
if [[ ! -f $STATE_FILE ]] || [[ $(date -u '+%u') == 1 ]]; then
    RABBIT_TYPE=full
else
    cp -- "$STATE_FILE" "$DAILY_DIR/rabbitmq.snar"
fi
RABBIT_ARCHIVE=$DAILY_DIR/rabbitmq-data-$RABBIT_TYPE-$TIMESTAMP.tar.gz
RABBIT_NEXT_STATE=$DAILY_DIR/rabbitmq.snar
log "Criando backup $RABBIT_TYPE do volume RabbitMQ"
RABBIT_STOPPED=1
docker service scale "$RABBIT_SERVICE=0" >/dev/null
for ((attempt = 0; attempt < 60; attempt++)); do
    CURRENT_RABBIT=$(container_id "$RABBIT_SERVICE")
    [[ -z $CURRENT_RABBIT ]] && break
    sleep 2
done
CURRENT_RABBIT=$(container_id "$RABBIT_SERVICE")
[[ -z $CURRENT_RABBIT ]] || fail "RabbitMQ nao encerrou a tarefa antes do limite"
sync
tar  --listed-incremental="$RABBIT_NEXT_STATE"  --create  --file=-  --directory="$RABBIT_MOUNT"  --numeric-owner  --acls  --xattrs  . |
    gzip -1 > "$RABBIT_ARCHIVE"
gzip -t -- "$RABBIT_ARCHIVE"
tar -tzf "$RABBIT_ARCHIVE" >/dev/null
if ! docker service scale "$RABBIT_SERVICE=1" >/dev/null || ! wait_for_rabbit; then
    fail "RabbitMQ nao voltou a responder apos a captura"
fi
RABBIT_STOPPED=0
write_checksum "$RABBIT_ARCHIVE"
cp -- "$RABBIT_NEXT_STATE" "$DAILY_DIR/rabbitmq-state-$TIMESTAMP.snar"
write_checksum "$DAILY_DIR/rabbitmq-state-$TIMESTAMP.snar"

log "Enviando backup diario para o S3"
aws s3 sync "$DAILY_DIR/" "s3://$BUCKET/$S3_PREFIX/daily/$BACKUP_DATE/"  --sse AES256  --region "$AWS_REGION"
cp -- "$RABBIT_NEXT_STATE" "$STATE_DIR/rabbitmq.snar.tmp"
chmod 600 "$STATE_DIR/rabbitmq.snar.tmp"
mv -f -- "$STATE_DIR/rabbitmq.snar.tmp" "$STATE_FILE"

log "Removendo objetos com mais de 90 dias"
S3_LISTING=$WORKDIR/s3-listing.txt
aws s3 ls "s3://$BUCKET/$S3_PREFIX/" --recursive --region "$AWS_REGION" > "$S3_LISTING"
CUTOFF=$(date -u -d '90 days ago' '+%s')
while read -r modified_date modified_time size key; do
    [[ $modified_date =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ && -n $key ]] || continue
    MODIFIED=$(date -u -d "$modified_date $modified_time" '+%s') ||
        fail "Data de objeto S3 invalida: $modified_date $modified_time"
    if (( MODIFIED < CUTOFF )); then
        aws s3 rm "s3://$BUCKET/$key" --region "$AWS_REGION"
    fi
done < "$S3_LISTING"

log "Backup MySQL/RabbitMQ concluido"
