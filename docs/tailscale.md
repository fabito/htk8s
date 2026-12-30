# Reach Jellyfin away from home with Tailscale

The `overlays/x86-intel-gpu` overlay runs a small [Tailscale](https://tailscale.com/) app that gives you private remote access to Jellyfin: films, TV, music, and books. The app joins your private Tailscale network, called a tailnet, as a device named `jellyfin`. Phones that can reach the device open Jellyfin at `https://jellyfin.<your-tailnet>.ts.net`.

Nothing is exposed to the internet, and your router needs no port forwarding. The device forwards HTTPS to the `jellyfin` Service and to nothing else, so it doesn't share the other apps or your home network.

## Turn it on

Create the Secret in step 5 before you deploy. The pod can't start without it.

1. [Create a Tailscale account](https://login.tailscale.com/start). The free Personal plan is enough.

2. Open the [DNS page](https://login.tailscale.com/admin/dns) of the Tailscale admin console. Turn on **MagicDNS** if it is off. Under **HTTPS Certificates**, select **Enable HTTPS**.

   Certificates are recorded in public logs, so anyone can find the name `jellyfin.<your-tailnet>.ts.net`. The name doesn't give anyone access. See [Enabling HTTPS](https://tailscale.com/docs/how-to/set-up-https-certificates).

3. Open the [Access controls page](https://login.tailscale.com/admin/acls/file) and add a tag to the policy file:

   ```json
   "tagOwners": {
     "tag:jellyfin": [],
   },
   ```

   A device with a tag doesn't belong to a person, and its login doesn't expire by default.

4. Open the [Keys page](https://login.tailscale.com/admin/settings/keys) and select **Generate auth key**. Leave **Reusable** and **Ephemeral** off. Turn on **Tags** and select `tag:jellyfin`. The key works once, and it expires after 90 days at most.

5. Create the Secret. Run this command, paste the key, and press Enter. The key isn't displayed and doesn't reach your shell history:

   ```bash
   read -rs KEY && kubectl -n htpc create secret generic tailscale-auth --from-literal=TS_AUTHKEY="$KEY"; unset KEY
   ```

   Never commit the key. On a new cluster, run `kubectl create namespace htpc` first.

6. Deploy `overlays/x86-intel-gpu`. If you use Argo CD, a merge to `master` deploys it.

Keep the Secret after the first login. The app stores its login in `/opt/htpc/tailscale` and doesn't use the key again, but Kubernetes needs the Secret each time the pod starts.

## Check that it works

1. Check that the pod is `Running`:

   ```bash
   kubectl -n htpc get pods -l run=tailscale
   ```

2. Check that the device forwards to Jellyfin. The output must include `https://jellyfin.<your-tailnet>.ts.net` and `http://jellyfin:8096`:

   ```bash
   kubectl -n htpc exec deploy/tailscale -- tailscale serve status
   ```

3. [Connect a phone](#connect-a-phone), turn off its Wi-Fi, and open `https://jellyfin.<your-tailnet>.ts.net` in a browser. The first visit can be slow while Tailscale gets the certificate.

| Problem | Cause and fix |
|---|---|
| The pod shows `CreateContainerConfigError` | The Secret is missing. Only this pod waits, and the other apps keep running. Create the Secret, and the pod starts without a restart. |
| The pod keeps restarting, and its logs contain `failed to auth tailscale` | The key is wrong, used, or expired. Run `kubectl -n htpc delete secret tailscale-auth`, then repeat steps 4 and 5 of [Turn it on](#turn-it-on). |
| `serve status` shows `No serve config` | HTTPS certificates are off. Repeat step 2 of [Turn it on](#turn-it-on), then run `kubectl -n htpc rollout restart deploy/tailscale`. |
| The device is named `jellyfin-1` | The tailnet already has a device named `jellyfin`. Remove or rename the old device, then rename this one. |

## Connect a phone

1. Install Tailscale from the Google Play Store and sign in:

   - On your own phone, use the account from step 1.
   - For another person, open the [Machines page](https://login.tailscale.com/admin/machines), open the menu next to `jellyfin`, and select **Share**. That person accepts the invite with their own Tailscale account and sees only this device. See [Sharing](https://tailscale.com/docs/features/sharing).

   A phone's login expires after 180 days by default, and then the person has to sign in again.

2. Add the Tailscale address to a player:

   - **Jellyfin for Android**, for all media. On the **Connect to Server** screen, enter `https://jellyfin.<your-tailnet>.ts.net` and tap **Connect**. If the app already uses your home address, choose **Select Server** in its menu first.
   - **Symfonium**, for music. Open **Settings > Manage media providers**, select your Jellyfin server, and choose **Edit**. Tap **Add secondary connection** and enter `jellyfin.<your-tailnet>.ts.net` with HTTPS and port 443. Tailscale must be connected when you save, because Symfonium tests the address. See [Symfonium's Jellyfin settings](https://docs.symfonium.app/wiki/providers/jellyfin-media-provider-configuration/).

## Limit what each person sees

Anyone who can reach the device reaches the whole Jellyfin server. By default, that is every device in your tailnet and every person you share `jellyfin` with.

In Jellyfin, open **Dashboard > Users** and create one account per person. Leave **Allow this user to manage the server** off. On the **Access** tab, turn off **Enable access to all libraries** and select the libraries that the person can see.

## If video buffers

Video needs far more of your home connection's upload speed than music. To use less, choose a lower quality in the Jellyfin app, under **Settings > Playback > Home network quality**.

Use **Home network quality** even when you are away. Jellyfin sees the address of the Tailscale pod, not of the phone, so with its default network settings it treats every Tailscale viewer as local. **Internet quality** and the bitrate limits for remote users have no effect. A lower quality makes Jellyfin transcode, so [turn on the GPU](jellyfin-gpu.md) first.

The connection type also matters. Tailscale connects the phone directly to the pod when it can, and otherwise sends the traffic through a relay. Both are encrypted, but [a relay is generally slower](https://tailscale.com/docs/reference/connection-types). A relay is likely on mobile data, because k3s's default pod network changes the outgoing port for each connection. To see which one a phone uses, run this command while it plays something, and look for `direct` or `relay`:

```bash
kubectl -n htpc exec deploy/tailscale -- tailscale status
```

## Turn it off

1. Revert the commit that added the app to `overlays/x86-intel-gpu/kustomization.yaml`. Argo CD then deletes the pod. If you don't use Argo CD, run `kubectl -n htpc delete -k base/tailscale` before you revert.

2. On the [Machines page](https://login.tailscale.com/admin/machines), open the menu next to `jellyfin` and select **Remove**.

3. Delete the Secret:

   ```bash
   kubectl -n htpc delete secret tailscale-auth
   ```

4. On the node, delete the stored login:

   ```bash
   sudo rm -r /opt/htpc/tailscale
   ```
