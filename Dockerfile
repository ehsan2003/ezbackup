# ---- Builder Stage ----
# This stage compiles the 'cronwait' utility.
FROM rust:1-slim as builder

# Install cronwait from crates.io
# Using --locked to ensure reproducible builds
RUN cargo install --locked cronwait

# ---- Final Stage ----
# This is the main image for the backup service.
# The BASE_IMAGE argument allows users to build this Dockerfile on top of
# different base images, like postgres, mysql, or a plain alpine.
ARG BASE_IMAGE=alpine:latest
FROM ${BASE_IMAGE}

# Install dependencies. This script handles both apt (Debian/Ubuntu) and apk (Alpine).
# We need bash (for the script), curl (for sending to bots), coreutils (for split/stat),
# and ca-certificates (for HTTPS).
RUN if [ -x /usr/bin/apt-get ]; then \
        apt-get update && apt-get install -y --no-install-recommends bash curl coreutils ca-certificates && rm -rf /var/lib/apt/lists/*; \
    elif [ -x /sbin/apk ]; then \
        apk add --no-cache bash curl coreutils ca-certificates; \
    else \
        echo "Unsupported package manager. Please install bash, curl, coreutils, and ca-certificates manually." && exit 1; \
    fi

# Copy the cronwait binary from the builder stage
COPY --from=builder /usr/local/cargo/bin/cronwait /usr/local/bin/cronwait

# Copy the backup script into the container
COPY backup.sh /backup.sh
RUN chmod +x /backup.sh

# Set the entrypoint to our backup script
ENTRYPOINT ["/backup.sh"]
