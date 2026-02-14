# syntax=docker/dockerfile:1

# -------------------------------------------------------------------
# STAGE 1: BUILDER (Alpine Linux)
# -------------------------------------------------------------------
FROM timescale/timescaledb:latest-pg18 AS builder

# 2. Install Build Dependencies
# Alpine separates development headers into "-dev" packages.
# We need 'build-base' (gcc/make), cmake, and the geo libraries.
RUN apk add --no-cache \
    build-base \
    gcc \
    g++ \
    cmake \
    git \
    autoconf \
    automake \
    libtool \
    gettext-dev \
    perl \
    file \
    coreutils \
    # Geo Libraries
    geos-dev \
    proj-dev \
    gdal-dev \
    libxml2-dev \
    json-c-dev \
    protobuf-c-dev \
    # Additional PostGIS dependencies
    sfcgal-dev

# 3. Build H3-PG Extension
COPY h3-pg /usr/src/h3-pg
WORKDIR /usr/src/h3-pg

# Build H3 using CMake
RUN mkdir build && cd build && \
    cmake .. -DCMAKE_BUILD_TYPE=Release && \
    make && \
    make install

# 4. Build PostGIS Extension
COPY postgis /usr/src/postgis
WORKDIR /usr/src/postgis

RUN ./autogen.sh && \
    ./configure \
    --with-protobuf \
    --with-raster \
    --with-topology \
    --with-sfcgal && \
    make with_llvm=no && \
    make with_llvm=no install

# -------------------------------------------------------------------
# STAGE 2: RUNTIME (Alpine Linux)
# -------------------------------------------------------------------
FROM timescale/timescaledb:latest-pg18

# 2. Install Runtime Dependencies
# We install the shared libraries (no "-dev") required to run the extensions.
RUN apk add --no-cache \
    geos \
    proj \
    gdal \
    libxml2 \
    json-c \
    protobuf-c \
    sfcgal

# 3. Copy Extension Artifacts from Builder
# Alpine Postgres usually keeps extensions in /usr/local/share/postgresql/extension
# and libs in /usr/local/lib/postgresql

# H3 Artifacts
COPY --from=builder /usr/local/lib/postgresql/h3*.so /usr/local/lib/postgresql/
COPY --from=builder /usr/local/share/postgresql/extension/h3* /usr/local/share/postgresql/extension/

# PostGIS Artifacts
COPY --from=builder /usr/local/lib/postgresql/postgis*.so /usr/local/lib/postgresql/
COPY --from=builder /usr/local/share/postgresql/extension/postgis* /usr/local/share/postgresql/extension/
# Copy additional PostGIS modules (raster, topology, sfcgal, etc)
COPY --from=builder /usr/local/lib/postgresql/ /usr/local/lib/postgresql/
COPY --from=builder /usr/local/share/postgresql/extension/ /usr/local/share/postgresql/extension/
# Copy PostGIS command-line tools
COPY --from=builder /usr/local/bin/shp2pgsql /usr/local/bin/
COPY --from=builder /usr/local/bin/pgsql2shp /usr/local/bin/
COPY --from=builder /usr/local/bin/raster2pgsql /usr/local/bin/
COPY --from=builder /usr/local/bin/postgis* /usr/local/bin/

# 4. Final Configuration
USER postgres
CMD ["postgres"]
