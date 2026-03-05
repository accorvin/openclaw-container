FROM python:3.11-slim

# Install system dependencies
RUN apt-get update && apt-get install -y \
    ffmpeg \
    wget \
    && rm -rf /var/lib/apt/lists/*

# Install whisper.cpp from source
WORKDIR /tmp
RUN apt-get update && apt-get install -y git build-essential cmake && \
    git clone https://github.com/ggerganov/whisper.cpp.git && \
    cd whisper.cpp && \
    make && \
    # Copy binary and all shared libraries
    cp $(find . -name "whisper-cli" -type f) /usr/local/bin/whisper-cli && \
    find . -name "*.so*" -type f -exec cp {} /usr/local/lib/ \; && \
    # Update library cache
    ldconfig && \
    # Verify all libraries are found
    ldd /usr/local/bin/whisper-cli && \
    cd /tmp && rm -rf whisper.cpp && \
    apt-get remove -y git build-essential cmake && \
    apt-get autoremove -y && \
    rm -rf /var/lib/apt/lists/*

# Install Flask for HTTP API
RUN pip install --no-cache-dir flask gunicorn

# Create app directory
WORKDIR /app

# Copy whisper API (includes OpenAI-compatible /v1/audio/transcriptions endpoint)
COPY whisper-api.py /app/

EXPOSE 8080

# Run with gunicorn
CMD ["gunicorn", "--bind", "0.0.0.0:8080", "--workers", "2", "--timeout", "120", "whisper-api:app"]
