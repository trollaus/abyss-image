# Abyss engine (the fork's release CUDA build, sm_86/89/120) + Python server, for DeepSeek V4.1 Flash, and the CPU
# image encoder. The tarball bundles cudart / cuBLAS / cuBLASLt; the host's nvidia driver (580+, 610+ recommended)
# provides libcuda. The ARGs below are what the image is; README.md has the pipeline and the pins.
# The engine's repo: a fork of zephel01/Abyss (README, "The fork").
ARG ABYSS_REPO=juhovan/Abyss
# The fork's release, also the image's tag. Renovate moves it together with the SHA-256.
ARG ABYSS_VERSION=v1.3.322-slots.1
# The release's abyss-engine-cuda-linux-x64.tar.gz. Its PREBUILT.json names the commit it was built from, which is
# the commit the server and the image encoder are fetched by.
ARG ABYSS_ENGINE_SHA256=e6229504137f77cff0bce74bebef7cebd999768351174253303705728fdbe43f
# llama.cpp b11870, the first with DeepSeek V4.1's deepseek41v projector (the engine's own llama.cpp pin is older).
ARG LLAMA_CPP_VISION_COMMIT=74bca3950054eed1795f525cb9cf06bfe796492d

# The engine and the source tree of its commit.
FROM debian:trixie AS source
ARG ABYSS_REPO
ARG ABYSS_VERSION
ARG ABYSS_ENGINE_SHA256
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl git \
    && rm -rf /var/lib/apt/lists/*
RUN curl -fsSL "https://github.com/${ABYSS_REPO}/releases/download/${ABYSS_VERSION}/abyss-engine-cuda-linux-x64.tar.gz" -o /engine.tar.gz \
    && echo "${ABYSS_ENGINE_SHA256}  /engine.tar.gz" | sha256sum -c \
    && mkdir /engine && tar xzf /engine.tar.gz -C /engine --strip-components=1 && rm /engine.tar.gz
RUN commit=$(sed -n 's/.*"commit": "\([0-9a-f]\{40\}\)".*/\1/p' /engine/PREBUILT.json) \
    && test -n "$commit" \
    && git init /Abyss && git -C /Abyss remote add origin https://github.com/${ABYSS_REPO}.git \
    && git -C /Abyss fetch --depth 1 origin "$commit" && git -C /Abyss checkout -f FETCH_HEAD

# strata-vision (tools/vision on llama.cpp's mtmd): the releases carry no image encoder. CPU only, AVX2 baseline.
FROM debian:trixie AS vision
ARG LLAMA_CPP_VISION_COMMIT
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates git cmake ninja-build g++ \
    && rm -rf /var/lib/apt/lists/*
RUN git init /llama && git -C /llama remote add origin https://github.com/ggml-org/llama.cpp.git \
    && git -C /llama fetch --depth 1 origin ${LLAMA_CPP_VISION_COMMIT} && git -C /llama checkout -f FETCH_HEAD
COPY --from=source /Abyss /src
RUN cmake -S /src/tools/vision -B /build -G Ninja -DCMAKE_BUILD_TYPE=Release -DLLAMA_DIR=/llama -DSTRATA_PORTABLE=ON \
    && cmake --build /build --target strata-vision

FROM debian:trixie
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates python3 python3-venv git curl \
    && rm -rf /var/lib/apt/lists/*
COPY --from=source /Abyss /Abyss
WORKDIR /Abyss
# Pinned to the venv measured on the trial build (2026-11-22); bump the pins with ABYSS_VERSION.
RUN python3 -m venv .venv \
    && .venv/bin/pip install --no-cache-dir \
        numpy==2.5.5 Jinja2==3.1.6 regex==2026.11.19 PyYAML==6.0.4 \
        tqdm==4.70.1 requests==2.34.2 pillow==13.0.0 psutil==7.2.2
COPY --from=source /engine build
RUN .venv/bin/python -m py_compile serve/server.py tools/iq_pack.py
COPY --from=vision /build/bin/strata-vision build/strata-vision
EXPOSE 8082
CMD [".venv/bin/python", "serve/server.py", "--engine", "strata", "--config", "abyss-dsv41.json", "--port", "8082"]
