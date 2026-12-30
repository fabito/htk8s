## For AI Agents

This document provides instructions for AI coding agents on how to work with this repository.

### Project Structure

This project uses `kustomize` to manage Kubernetes manifests. Nothing rendered is committed: `kubectl apply -k` and Argo CD build the kustomize directories directly.

- `base/`: Contains the base Kubernetes manifests for each application.
- `overlays/`: Contains kustomize overlays for different environments (e.g., `x86`, `armhf`). Image tags are pinned here. `x86-intel-gpu` layers on `x86`, adds Intel's GPU device plugin, gives Jellyfin the GPU, and adds a Tailscale app (`base/tailscale`) for private remote access to Jellyfin. That app needs a Secret created by hand, so it isn't in `base/kustomization.yaml`.
- `argocd/`: Contains the Argo CD install and the `Application` resources. Argo CD deploys `overlays/x86-intel-gpu` and `argocd` from `master`, so a merge to `master` is a deployment. CI's integration test still deploys `overlays/x86`, because the runner has no GPU.

### Making Changes

1.  **Modify the Base Manifests**: If you need to add a new application or modify an existing one, make your changes in the `base` directory. This usually involves:
    -   Creating a new directory for the application (e.g., `base/new-app/`).
    -   Adding a `kustomization.yaml` to the new application directory.
    -   Adding the new application to the `base/kustomization.yaml`.

2.  **Check the Rendered Output**: Build every overlay your change affects and read the result:

    ```bash
    kubectl kustomize overlays/x86
    kubectl kustomize overlays/x86-intel-gpu
    kubectl kustomize overlays/armhf
    ```
