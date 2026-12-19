# Pin the k3s node IP

k3s chooses the node's IP address once, when it starts. It takes the address of the network interface that has the default route. If that address later changes, k3s keeps using the old one until it restarts.

This is a problem on a machine that gets its address from DHCP, or that has both wired and Wi-Fi interfaces. The `kubernetes` service (`10.43.0.1`) keeps pointing at the old address, so pods can't reach the Kubernetes API. The apps in `htpc` keep running, because they never call the API. Argo CD does call it, so Argo CD stops syncing and nothing in this repo reaches the cluster.

## Symptoms

- Argo CD shows the `htpc` application as OutOfSync on an old commit, and new commits never arrive.
- `argocd-server` is in `CrashLoopBackOff`.
- Argo CD logs contain `dial tcp 10.43.0.1:443: i/o timeout`.

## Check

Compare the address k3s uses with the addresses the machine has:

```bash
kubectl get nodes -o wide                  # INTERNAL-IP column
kubectl get endpoints kubernetes
ip -4 -br addr
```

If `INTERNAL-IP` isn't in the `ip` output, k3s is using a stale address.

## Fix

1. In your router, reserve a fixed DHCP address for the wired interface. To find its MAC address, run `ip -br link`.

2. Tell k3s to use that address. Replace `192.168.178.85` with your reserved address:

   ```bash
   printf 'node-ip: 192.168.178.85\n' | sudo tee /etc/rancher/k3s/config.yaml
   ```

3. Restart k3s. Running pods keep running, and the Kubernetes API is unavailable for a few seconds:

   ```bash
   sudo systemctl restart k3s
   ```

4. Check the result. `INTERNAL-IP` must show the new address. The `kubernetes` endpoint can list the old address for up to a minute after the restart.

   ```bash
   kubectl get nodes -o wide
   kubectl get endpoints kubernetes
   ```

Argo CD recovers on its own after the API is reachable again. It syncs the latest commit within a few minutes.

> [!WARNING]
> With `node-ip` set, k3s uses that address even if the machine no longer has it, and the cluster breaks the same way. Keep the router reservation in place. To undo the change, delete `/etc/rancher/k3s/config.yaml` and restart k3s.

## Background

The NUC that runs this setup has a wired interface (`enp88s0`, `192.168.178.85`) and a Wi-Fi interface (`wlo1`). k3s last started on 28 June 2026 and took the Wi-Fi address, `192.168.178.13`, probably because the wired interface wasn't up yet. When the Wi-Fi address changed, Argo CD lost the API. It last checked the repo on 20 September 2026. On 19 December 2026 k3s was pinned to the wired address with the steps above.
