# trollaus/abyss-image

The Docker image consumed by an `abyss` ansible container role - the role
pulls a digest-pinned reference of this image and never builds on the host.
The image packages the release artifacts of
[juhovan/Abyss](https://github.com/juhovan/Abyss), a fork of
[zephel01/Abyss](https://github.com/zephel01/Abyss) (below, "The fork"). This
repo adds no code: the engine is the release's prebuilt CUDA tarball, the server
is fetched at the commit that tarball was built from, and the Python venv is
pinned. One program is compiled here: the CPU image encoder `strata-vision`
(Abyss's `tools/vision` at the same commit, on llama.cpp's mtmd at
`LLAMA_CPP_VISION_COMMIT`, b11870 - the first with DeepSeek V4.1's
`deepseek41v` projector), because the releases carry none. The `ARG` pins at
the top of `Dockerfile` (`ABYSS_REPO`, `ABYSS_VERSION`, `ABYSS_ENGINE_SHA256`,
`LLAMA_CPP_VISION_COMMIT`) are the single source of truth for what is in the
image. Renovate does not track `LLAMA_CPP_VISION_COMMIT` (llama.cpp tags several
builds a day); move it by hand when a release's encoder needs a newer one.

## Pipeline

```
new juhovan/Abyss release
  -> weekly: Renovate opens a PR that moves ABYSS_VERSION and
     ABYSS_ENGINE_SHA256
  -> the PR build (.github/workflows/abyss-image.yml) is the gate: the engine
     tarball's `sha256sum -c`, the fetch of the commit its PREBUILT.json names,
     the encoder's compile, the pip install, py_compile
  -> merge: CI publishes ghcr.io/trollaus/abyss-image:<ABYSS_VERSION> (the fork
     release, eg. v1.3.322-slots.1), :sha-<commit> and :latest, and prints the
     pinned image line
  -> the consuming role's Renovate proposes the new release tag -> deploy
     --tags abyss
```

The build is self-verifying on every run: the SHA-256 fixes the tarball, and the
tarball fixes the commit, so a moved tag or a replaced release asset changes
nothing.

## The fork

juhovan/Abyss carries one change on top of an upstream release: DeepSeek V4.1's
conversation slots also keep conversations with pictures. Slots
(`STRATA_GLM_SLOTS`) set a conversation aside in host RAM and take it back when
its next turn arrives, so agents whose turns interleave do not re-read each
other's prompts. Upstream has had them for V4.1 since v1.3.292, for text only.

- Its branch `v41-conv-slots` is the change rebased on an upstream release
  tag. A fork release is that branch's tip tagged `v<upstream>-slots.<n>`
  (e.g. `v1.3.322-slots.1`).
- Pushing the tag runs the fork's copy of upstream's `prebuilt.yml`: it builds
  the Linux and Windows engines (CUDA 13.3, sm_86/89/120a) and attaches them
  and `SHA256SUMS` to the tag's release, the same assets an upstream release
  has. The engine's `PREBUILT.json` then names the tagged commit, which the
  Dockerfile fetches the server by.
- Following upstream is a manual step: rebase the branch on a newer upstream
  tag, test it, tag the next `-slots.<n>` release. Renovate here then opens
  the bump PR as for any release.

## Updating

Renovate does the whole bump, once a week (`renovate.json`, `customManagers`).
Its `github-release-attachments` datasource finds the pinned SHA-256 in the
current release's `SHA256SUMS` and takes the same file's from the new one. A
custom versioning orders the `v<upstream>-slots.<n>` tags; Renovate's default
ignores `-slots.<n>` and would miss a second fork release of one upstream version.

Merge the PR when its build passes, then deploy the role once its own Renovate PR
is merged. A manual run of the workflow on master (workflow_dispatch) rebuilds
and re-publishes the same tags.

Check the pip pins against a new release when a bump lands (the comment above
the `pip install` in the Dockerfile) and bump them in the same PR.

## Cost model

This repo and the fork are public, so their workflows run on GitHub's
standard hosted runners at no cost; neither uses larger runners.

- **This repo:** the workflow runs on `pull_request` and `push`
  **paths-filtered** to this pipeline's own files (`Dockerfile`, the workflow,
  `renovate.json`), so it never runs on unrelated PRs. A
  `docker build` is a ~2-6 min job (a pinned `debian:trixie` base, two git
  fetches, the encoder's CPU compile, a pinned pip list and the engine tarball
  download).
- **The fork:** one release build per tag, 1-3 hours (the CUDA compile, Linux
  and Windows). The job limit of a hosted runner is 6 hours.
- **Renovate (hosted):** the weekly schedule opens at most one PR a week.

## Pulling the image

The consuming role pins
`ghcr.io/trollaus/abyss-image:<ABYSS_VERSION>@sha256:<digest>` in its static
`docker-compose.yml` (see the role's README, "Image"). This repo is public, so
the ghcr package is public and the host pulls it anonymously - no registry
login needed. If the owner ever makes the package private, the host pulls it
with a registry login (e.g. a `docker_registry_logins` entry in the parent
repo's secret vars, rendered into the host's docker config).
