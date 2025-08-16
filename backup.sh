#!/bin/bash
set -eo pipefail

# ==================================================================================
# EZBACKUP - A simple backup script for databases and files to Telegram/Bale
# ==================================================================================

# --- Configuration from Environment Variables with Defaults ---
BOT_TOKEN=${BOT_TOKEN}
CHAT_ID=${CHAT_ID}
BOT_BASE_URL=${BOT_BASE_URL:-"https://api.telegram.org/bot"}
MAX_FILE_SIZE=${MAX_FILE_SIZE:-"50M"}
SCHEDULE=${SCHEDULE}
DATABASE_URL=${DATABASE_URL}
BACKUP_NAME=${BACKUP_NAME:-"backup"}

# --- Global Variables ---
DATABASE_TYPE=""
BACKUP_FILE=""
TIMESTAMP=$(date "+%Y-%m-%d_%H-%M-%S")

# --- Helper Functions ---

# Function to send a text message
send_message() {
    local message_text="$1"
    curl -s -X POST "${BOT_BASE_URL}${BOT_TOKEN}/sendMessage" \
        -d "chat_id=${CHAT_ID}" \
        -d "text=${message_text}" > /dev/null
}

# Function to send a file/document
send_document() {
    local file_path="$1"
    local caption="$2"
    curl -s -X POST "${BOT_BASE_URL}${BOT_TOKEN}/sendDocument" \
        -F "chat_id=${CHAT_ID}" \
        -F "document=@${file_path}" \
        -F "caption=${caption}" > /dev/null
}

# Function to report failure and exit
report_failure() {
    local error_message="$1"
    echo "Error: $error_message"
    send_message "❌ Backup failed for ${BACKUP_NAME}. Reason: ${error_message}. Please check the container logs for more details."
    exit 1
}

# Trap errors to call the report_failure function
trap 'report_failure "An unexpected error occurred on line $LINENO."' ERR

# Function to parse MAX_FILE_SIZE (e.g., 50M, 1G) into bytes
parse_size_to_bytes() {
    local size_str=$1
    local size=${size_str//[^0-9]/}
    local unit=${size_str//[0-9]/}
    
    case $(echo "$unit" | tr '[:lower:]' '[:upper:]') in
        M|MB)
            echo $((size * 1024 * 1024))
            ;;
        G|GB)
            echo $((size * 1024 * 1024 * 1024))
            ;;
        *)
            echo "$size"
            ;;
    esac
}

# --- Database and Backup Logic ---

# Function to parse DATABASE_URL
parse_database_url() {
    local uri=$1
    
    # Determine protocol
    if [[ $uri == postgres://* || $uri == postgresql://* ]]; then
        DATABASE_TYPE="postgres"
        PG_USER=$(echo "$uri" | sed -E 's/^postgres(ql)?:\/\/([^:]+):.*/\2/')
        PG_PASSWORD=$(echo "$uri" | sed -E 's/^postgres(ql)?:\/\/[^:]+:([^@]+)@.*/\2/')
        PG_HOST=$(echo "$uri" | sed -E 's/^postgres(ql)?:\/\/[^@]+@([^:]+).*/\2/')
        PG_PORT=$(echo "$uri" | sed -E 's/.*:([0-9]+)\/.*/\1/')
        PG_DBNAME=$(echo "$uri" | sed -E 's/.*\/([^?]+).*/\1/')
    elif [[ $uri == mysql://* ]]; then
        DATABASE_TYPE="mysql"
        MYSQL_USER=$(echo "$uri" | sed -E 's/^mysql:\/\/(.+):.+@.+/\1/')
        MYSQL_PASSWORD=$(echo "$uri" | sed -E 's/^mysql:\/\/.+:(.+)@.+/\1/')
        MYSQL_HOST=$(echo "$uri" | sed -E 's/^mysql:\/\/.+@(.+):.+/\1/')
        MYSQL_PORT=$(echo "$uri" | sed -E 's/^mysql:.+@.+:(.+)\/.+/\1/')
        MYSQL_DBNAME=$(echo "$uri" | sed -E 's/^mysql:.+\/(.+)$/\1/')
    elif [[ $uri == file://* ]]; then
        DATABASE_TYPE="file"
        BACKUP_PATH=${uri#"file://"}
    elif [[ $uri == dir://* ]]; then
        DATABASE_TYPE="dir"
        BACKUP_PATH=${uri#"dir://"}
    else
        report_failure "Unsupported DATABASE_URL protocol. Use postgres://, mysql://, file://, or dir://."
    fi
}

# Function to check for required command-line tools
check_dependencies() {
    if ! command -v cronwait &> /dev/null; then
        report_failure "'cronwait' is not installed or not in PATH."
    fi
    if ! command -v curl &> /dev/null; then
        report_failure "'curl' is not installed. Please use a base image with curl."
    fi

    case "$DATABASE_TYPE" in
        "postgres")
            if ! command -v pg_dump &> /dev/null; then
                report_failure "'pg_dump' not found. Are you using the correct postgres base image for your backup container?"
            fi
            ;;
        "mysql")
            if ! command -v mysqldump &> /dev/null; then
                report_failure "'mysqldump' not found. Are you using the correct mysql base image for your backup container?"
            fi
            ;;
        "file"|"dir")
            if ! command -v tar &> /dev/null; then
                report_failure "'tar' not found. Please use a base image with tar installed."
            fi
            ;;
    esac
}

# --- Backup Execution Functions ---

do_postgres_backup() {
    BACKUP_FILE="/tmp/${BACKUP_NAME}_${TIMESTAMP}.dump"
    echo "Starting PostgreSQL backup for database '${PG_DBNAME}'..."
    export PGPASSWORD=$PG_PASSWORD
    pg_dump -Fc -v --no-owner --no-acl -h "$PG_HOST" -p "$PG_PORT" -U "$PG_USER" -d "$PG_DBNAME" -f "$BACKUP_FILE"
    unset PGPASSWORD
    echo "PostgreSQL backup completed: ${BACKUP_FILE}"
}

do_mysql_backup() {
    BACKUP_FILE="/tmp/${BACKUP_NAME}_${TIMESTAMP}.sql.gz"
    echo "Starting MySQL backup for database '${MYSQL_DBNAME}'..."
    mysqldump -h "$MYSQL_HOST" -P "$MYSQL_PORT" -u "$MYSQL_USER" -p"$MYSQL_PASSWORD" "$MYSQL_DBNAME" | gzip > "$BACKUP_FILE"
    echo "MySQL backup completed: ${BACKUP_FILE}"
}

do_file_dir_backup() {
    BACKUP_FILE="/tmp/${BACKUP_NAME}_${TIMESTAMP}.tar.gz"
    echo "Starting backup for path '${BACKUP_PATH}'..."
    tar -czf "$BACKUP_FILE" -C "$(dirname "$BACKUP_PATH")" "$(basename "$BACKUP_PATH")"
    echo "Archive backup completed: ${BACKUP_FILE}"
}

# --- Main Execution Logic ---

main() {
    # --- Initial Checks ---
    if [ -z "$BOT_TOKEN" ] || [ -z "$CHAT_ID" ] || [ -z "$SCHEDULE" ] || [ -z "$DATABASE_URL" ]; then
        echo "Error: BOT_TOKEN, CHAT_ID, SCHEDULE, and DATABASE_URL environment variables must be set."
        exit 1
    fi

    parse_database_url "$DATABASE_URL"
    check_dependencies
    
    send_message "✅ Backup container started for '${BACKUP_NAME}'. Waiting for schedule: '${SCHEDULE}'"

    # --- Main Backup Loop ---
    while true; do
        echo "Waiting for next schedule: ${SCHEDULE}"
        cronwait "${SCHEDULE}"
        
        echo "Woke up! Starting backup process..."
        TIMESTAMP=$(date "+%Y-%m-%d_%H-%M-%S")

        case "$DATABASE_TYPE" in
            "postgres")
                do_postgres_backup
                ;;
            "mysql")
                do_mysql_backup
                ;;
            "file"|"dir")
                do_file_dir_backup
                ;;
        esac

        # --- File Splitting and Sending ---
        MAX_BYTES=$(parse_size_to_bytes "$MAX_FILE_SIZE")
        FILE_SIZE=$(stat -c%s "$BACKUP_FILE")

        if [ "$FILE_SIZE" -ge "$MAX_BYTES" ]; then
            echo "Backup file is larger than MAX_FILE_SIZE (${MAX_FILE_SIZE}). Splitting..."
            SPLIT_DIR="/tmp/splits_${TIMESTAMP}"
            mkdir -p "$SPLIT_DIR"
            split -b "$MAX_BYTES" -d "$BACKUP_FILE" "${SPLIT_DIR}/${BACKUP_NAME}_${TIMESTAMP}.part"
            
            PART_FILES=("${SPLIT_DIR}"/*)
            TOTAL_PARTS=${#PART_FILES[@]}
            
            send_message "📦 Backup for '${BACKUP_NAME}' on ${TIMESTAMP} is split into ${TOTAL_PARTS} parts. Sending now..."

            for i in "${!PART_FILES[@]}"; do
                part_file=${PART_FILES[$i]}
                part_num=$((i + 1))
                caption="Backup: ${BACKUP_NAME}
Date: ${TIMESTAMP}
Part: ${part_num} of ${TOTAL_PARTS}
To merge on Linux/macOS, run: cat ${BACKUP_NAME}_${TIMESTAMP}.part* > ${BACKUP_NAME}_restored"
                echo "Sending part ${part_num}/${TOTAL_PARTS}: ${part_file}"
                send_document "$part_file" "$caption"
            done
        else
            echo "Sending single backup file..."
            caption="Backup: ${BACKUP_NAME}
Date: ${TIMESTAMP}"
            send_document "$BACKUP_FILE" "$caption"
        fi

        # --- Cleanup ---
        echo "Cleaning up temporary files..."
        rm -f "$BACKUP_FILE"
        if [ -d "/tmp/splits_${TIMESTAMP}" ]; then
            rm -rf "/tmp/splits_${TIMESTAMP}"
        fi
        echo "Backup process complete. Waiting for next schedule."
    done
}

main
