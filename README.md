# EZBackup

[![Docker Hub](https://img.shields.io/docker/pulls/ehsan2003/ezbackup.svg)](https://hub.docker.com/r/ehsan2003/ezbackup)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

**EZBackup** is a simple, containerized backup solution that automates backing up your databases (PostgreSQL, MySQL) and files/directories. It runs on a cron schedule, creates a backup, and sends it directly to your **Telegram** or **Bale** chat.

It's designed to be lightweight and easy to configure, following the "one process per container" philosophy by using `cronwait` for scheduling instead of a full cron daemon.

## Features

- **Multiple Backup Sources**: Supports PostgreSQL, MySQL, single files, and entire directories.
- **Cron Scheduling**: Define your backup frequency with a standard cron expression.
- **Telegram & Bale Integration**: Receive your backups directly in a chat for easy access and monitoring.
- **Large File Splitting**: Automatically splits backups larger than a specified size (`MAX_FILE_SIZE`) into multiple parts.
- **Failure Notifications**: Get instant alerts in your chat if a backup fails.
- **Flexible Docker Images**: Built on top of official database images to ensure the right client tools (`pg_dump`, `mysqldump`) are always available.

## Image Tags

We provide pre-built images on Docker Hub under `ehsan2003/ezbackup`. The images are tagged based on the database type and version they support.

- **PostgreSQL**: `ehsan2003/ezbackup:pg_{POSTGRES_VERSION_TAG}`
  - Example: `ehsan2003/ezbackup:pg_16` (for PostgreSQL 16)
- **MySQL**: `ehsan2003/ezbackup:mysql_{MYSQL_VERSION_TAG}`
  - Example: `ehsan2003/ezbackup:mysql_8.0` (for MySQL 8.0)
- **Files/Directories**: `ehsan2003/ezbackup:files`
  - This is a generic image based on Alpine for backing up files and directories.

## How to Use

The easiest way to use EZBackup is with Docker Compose. Below are examples for different scenarios.

### Setting up your Bot

Before you start, you need a bot token and a chat ID.

1.  **Create a Bot**:
    *   **Telegram**: Talk to [@BotFather](https://t.me/BotFather) and follow the instructions to create a new bot. You will receive a `BOT_TOKEN`.
    *   **Bale**: If you are in Iran, you can use Bale. Create a bot via [@botfather](https://ble.ir/botfather) to get a `BOT_TOKEN`.

2.  **Get your Chat ID**:
    *   Send a message to your new bot.
    *   Run the following `curl` command in your terminal, replacing `<YOUR_BOT_TOKEN>` with your token:
        ```bash
        curl "https://api.telegram.org/bot<YOUR_BOT_TOKEN>/getUpdates"
        ```
    *   Look for the `"chat":{"id":...}` field in the JSON response. That number is your `CHAT_ID`.

#### Note for Users in Iran

If you are using a Bale bot, you must also set the `BOT_BASE_URL` environment variable to `https://tapi.bale.ai/bot`.

### Example 1: PostgreSQL Backup

This example shows how to back up a PostgreSQL database running in another container.

```yaml
# docker-compose.yml
version: '3.8'

services:
  db:
    image: postgres:16-alpine
    container_name: my_postgres_db
    environment:
      - POSTGRES_USER=myuser
      - POSTGRES_PASSWORD=mypassword
      - POSTGRES_DB=mydb
    volumes:
      - postgres_data:/var/lib/postgresql/data

  db_backup:
    image: ehsan2003/ezbackup:pg_16
    container_name: my_postgres_backup
    restart: always
    environment:
      - BOT_TOKEN=your_bot_token_here
      - CHAT_ID=your_chat_id_here
      - SCHEDULE=0 4 * * * # Every day at 4:00 AM
      - DATABASE_URL=postgres://myuser:mypassword@db:5432/mydb
      - BACKUP_NAME=my-app-db
      - MAX_FILE_SIZE=45M # Optional, default is 50M
    depends_on:
      - db

volumes:
  postgres_data:
```

### Example 2: MySQL Backup

This is similar to the PostgreSQL setup but uses a MySQL database and the corresponding EZBackup image.

```yaml
# docker-compose.yml
version: '3.8'

services:
  db:
    image: mysql:8.0
    container_name: my_mysql_db
    environment:
      - MYSQL_ROOT_PASSWORD=mysecretpassword
      - MYSQL_DATABASE=mydb
      - MYSQL_USER=myuser
      - MYSQL_PASSWORD=mypassword
    volumes:
      - mysql_data:/var/lib/mysql

  db_backup:
    image: ehsan2003/ezbackup:mysql_8.0
    container_name: my_mysql_backup
    restart: always
    environment:
      - BOT_TOKEN=your_bot_token_here
      - CHAT_ID=your_chat_id_here
      - SCHEDULE=0 0 * * 1 # Every Monday at midnight
      - DATABASE_URL=mysql://myuser:mypassword@db:3306/mydb
      - BACKUP_NAME=my-crm-db
    depends_on:
      - db

volumes:
  mysql_data:
```

### Example 3: Directory Backup

This example shows how to back up a directory from the host or another volume.

```yaml
# docker-compose.yml
version: '3.8'

services:
  app:
    image: some-app-image
    container_name: my_app
    volumes:
      - app_data:/app/data # A volume with important data

  files_backup:
    image: ehsan2003/ezbackup:files
    container_name: my_files_backup
    restart: always
    environment:
      - BOT_TOKEN=your_bot_token_here
      - CHAT_ID=your_chat_id_here
      - SCHEDULE=0 */6 * * * # Every 6 hours
      - DATABASE_URL=dir:///data_to_backup # Note the three slashes
      - BACKUP_NAME=my-app-data
    volumes:
      - app_data:/data_to_backup:ro # Mount the volume to be backed up (read-only is safer)

volumes:
  app_data:
```

## Environment Variables

| Variable | Required | Default | Description |
| :--- | :---: | :--- | :--- |
| `BOT_TOKEN` | **Yes** | - | Your Telegram or Bale bot token. |
| `CHAT_ID` | **Yes** | - | The chat ID to send backups and notifications to. |
| `SCHEDULE` | **Yes** | - | A cron expression defining the backup schedule (e.g., `"0 4 * * *"`). |
| `DATABASE_URL` | **Yes** | - | The connection string for the backup source. Use `postgres://`, `mysql://`, `file:///path/to/file`, or `dir:///path/to/dir`. |
| `BACKUP_NAME` | No | `backup` | A custom name for your backup files. |
| `MAX_FILE_SIZE` | No | `50M` | The maximum file size before splitting. Use `M` for megabytes, `G` for gigabytes (e.g., `45M`, `1G`). |
| `BOT_BASE_URL` | No | `https://api.telegram.org/bot` | The base URL for the bot API. Change this for Bale (`https://tapi.bale.ai/bot`). |

## License

This project is licensed under the MIT License. See the [LICENSE](LICENSE) file for details.
