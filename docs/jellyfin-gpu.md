# Transcode with an Intel GPU in Jellyfin

The `overlays/x86-intel-gpu` overlay gives the Jellyfin pod an Intel GPU. Jellyfin doesn't use the GPU until you turn on hardware acceleration in its settings.

The overlay needs a GPU that uses the `i915` kernel driver, and Kubernetes 1.30 or later.

## Turn it on

1. Deploy `overlays/x86-intel-gpu`. If you use Argo CD, a merge to `master` deploys it.

2. Check that the pod can see the GPU:

   ```bash
   kubectl -n htpc exec deploy/jellyfin -- ls /dev/dri
   ```

   The output must include `renderD128`. If the pod is `Pending` instead, the node has no free `gpu.intel.com/i915` resource. Check the plugin with `kubectl -n htpc logs daemonset/intel-gpu-plugin`.

3. In Jellyfin, open **Dashboard > Playback > Transcoding** and change these settings:

   | Setting | Value |
   |---|---|
   | Hardware acceleration | Intel QuickSync (QSV) |
   | QSV device | Leave empty |
   | Hardware decoding | H264, HEVC, MPEG2, VC1, VP8, VP9, AV1, HEVC 10bit, VP9 10bit |
   | Hardware encoding | On |
   | Intel low-power encoders | Off |
   | Throttle transcodes | On |

   The decoding list is what the Iris Xe GPU in an 11th generation Intel Core supports. For another GPU, run `vainfo` in the pod and select only the formats that it lists with `VAEntrypointVLD`:

   ```bash
   kubectl -n htpc exec deploy/jellyfin -- /usr/lib/jellyfin-ffmpeg/vainfo --display drm --device /dev/dri/renderD128
   ```

4. Play a video at a lower quality than the original, so that Jellyfin has to transcode it. The newest `FFmpeg.Transcode-*.log` file in `/opt/htpc/jellyfin/log` must contain `h264_qsv`.

## Turn it off

1. In Jellyfin, set **Hardware acceleration** to **None**. If you remove the GPU first, transcodes fail.
2. In `argocd/application.yaml`, set the `htpc` path back to `overlays/x86`.

## Why Jellyfin stops during an upgrade

The plugin offers one GPU, and the running pod holds it. With a rolling update, the new pod waits for the GPU and the old pod waits for the new one, so the upgrade never finishes. The overlay uses the `Recreate` strategy, which stops the old pod first. Jellyfin is unavailable until the new pod starts.
