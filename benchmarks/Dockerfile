#
# Licensed to the Apache Software Foundation (ASF) under one
# or more contributor license agreements.  See the NOTICE file
# distributed with this work for additional information
# regarding copyright ownership.  The ASF licenses this file
# to you under the Apache License, Version 2.0 (the
# "License"); you may not use this file except in compliance
# with the License.  You may obtain a copy of the License at
#
#   http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing,
# software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
# KIND, either express or implied.  See the License for the
# specific language governing permissions and limitations
# under the License.
#

# Single stage - the full JDK is needed for Gradle/Gatling compilation at runtime.
# Build context is this directory (benchmarks/):
#   docker build -t polaris-benchmarks benchmarks/
FROM eclipse-temurin:21-jdk

WORKDIR /app

# git: used by some Gradle plugins; Azure CLI: report upload in the entrypoint
RUN apt-get update && apt-get install -y git python3 python3-pip && \
    pip3 install --break-system-packages azure-cli && \
    rm -rf /var/lib/apt/lists/*

# Copy the benchmarks source from the build context
COPY . /app/

# Pre-compile to speed up the first run
RUN ./gradlew gatlingClasses --no-daemon

# Config file location, mounted at runtime (e.g. via a Kubernetes ConfigMap)
ENV APPLICATION_CONF_PATH=/app/config/application.conf

RUN chmod +x /app/gradlew /app/entrypoint.sh /app/run-scenario.sh

ENTRYPOINT ["/app/entrypoint.sh"]
CMD ["read-simulation"]
