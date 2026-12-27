![test](https://github.com/fabito/htk8s/workflows/test/badge.svg)

# HTPC powered by k3s

![htk8s diagrams](https://docs.google.com/drawings/d/e/2PACX-1vSsQfsfgHiHi0l-1w6pZhCYX-xz2xJNVwMrnKclkqYdEd6dIGJY9soY2lgtm1gyOnNSTYRbYkqvYCWU/pub?w=1373&amp;h=612)

This is my current [HTPC](https://en.wikipedia.org/wiki/Home_theater_PC) setup. It runs on [k3s](https://k3s.io/) - a lightweight and easy to install Kubernetes distribution.
It includes the following applications:

* [Sonarr](https://sonarr.tv/) for tv shows
* [Radarr](https://radarr.video/) for movies
* [Bazarr](https://github.com/morpheus65535/bazarr) for subtitles
* Transmission for torrents
* [Prowlarr](https://prowlarr.com/) for index management
* [Readarr](https://readarr.com/) for ebooks
* ~~[Emby](https://emby.media/)~~
* [Jellyfin](https://jellyfin.org/)
* [Seerr](https://docs.seerr.dev/) for media requests

Applications state (settings / db) and media files are stored in a shared volume of type `hostPath`. It does not use PVC and currently only works if the whole `htpc` namespace is deployed in the same node.

## Getting Started

### Quickstart

You need `git` installed, because `kubectl` uses it to fetch the overlay.

```bash
# for x86_64
kubectl apply -k "https://github.com/fabito/htk8s//overlays/x86?ref=master"

# for raspberry pi (ARM)
kubectl apply -k "https://github.com/fabito/htk8s//overlays/armhf?ref=master"
```

From a clone of this repo, run `kubectl apply -k overlays/x86` instead.

### The Gitops way

![argocd htpc application](https://drive.google.com/uc?id=1KI_7GVcP7QFWhQEiqS9Q4azE7-gpso2M)


```bash
# x86_64 only
kubectl apply -k "https://github.com/fabito/htk8s//argocd?ref=master"
```

On a new cluster, run this command twice. The first run ends with `no matches for kind "Application"`, because the cluster doesn't have the Argo CD resource types yet.

This will install [Argo CD](https://github.com/argoproj/argo-cd) along with the [htpc application](argocd/application.yaml). Then it will monitor this repo for changes and apply them to the cluster accordingly (more specifically the `overlays/x86`overlay).

You can access the ArgoCD UI at: https://localhost/argocd.

### Verifying the installation

All resources are created in the `htpc` namespace. So if you run:

```bash
k3s kubectl get all -n htpc
```

You should get something similar to:

```bash
NAME                                READY   STATUS    RESTARTS   AGE
pod/bazarr-795f88c5c9-w75l7         1/1     Running   0          24h
pod/emby-6f457df664-fqbmc           1/1     Running   0          24h
pod/radarr-5c965c7678-zt8sq         1/1     Running   0          24h
pod/sonarr-b65c8956-mxng4           1/1     Running   0          24h
pod/transmission-5f7fdc6cb5-nrtbb   1/1     Running   0          24h

NAME                   TYPE        CLUSTER-IP      EXTERNAL-IP   PORT(S)    AGE
service/bazarr         ClusterIP   10.43.43.224    <none>        6767/TCP   24h
service/emby           ClusterIP   10.43.212.198   <none>        8096/TCP   24h
service/radarr         ClusterIP   10.43.141.101   <none>        7878/TCP   24h
service/sonarr         ClusterIP   10.43.35.98     <none>        8989/TCP   24h
service/transmission   ClusterIP   10.43.184.198   <none>        9091/TCP   24h

NAME                           READY   UP-TO-DATE   AVAILABLE   AGE
deployment.apps/bazarr         1/1     1            1           24h
deployment.apps/emby           1/1     1            1           24h
deployment.apps/radarr         1/1     1            1           24h
deployment.apps/sonarr         1/1     1            1           24h
deployment.apps/transmission   1/1     1            1           24h

NAME                                      DESIRED   CURRENT   READY   AGE
replicaset.apps/bazarr-795f88c5c9         1         1         1       24h
replicaset.apps/emby-6f457df664           1         1         1       24h
replicaset.apps/radarr-5c965c7678         1         1         1       24h
replicaset.apps/sonarr-b65c8956           1         1         1       24h
replicaset.apps/transmission-5f7fdc6cb5   1         1         1       24h
```

You should also be able to reach each component's UI using the links below. Don't forget to replace `localhost` with the IP or the server name running k3s.

|App|URI
|---|---
|radarr|http://localhost/radarr
|sonarr|http://localhost/sonarr
|bazarr|http://localhost/bazarr
|prowlarr|http://localhost/prowlarr
|readarr|http://localhost/readarr
|transmission|http://localhost/transmission
|jellyfin|http://localhost/
|seerr|http://localhost:5055

Check the [ingress-route.yaml](base/ingress-route.yaml) for more details.

Each module except for Jellyfin and Seerr is configured to respond on a custom basepath (check the init containers logic for more details).

### Seerr

Seerr has its own port because it does not support a base path. On the first visit, the setup wizard asks for your servers. Use these in-cluster values:

|Server|Host|Port|URL base
|---|---|---|---
|Jellyfin|`jellyfin`|8096|none
|Radarr|`radarr`|7878|`/radarr`
|Sonarr|`sonarr`|8989|`/sonarr`

Until you finish the wizard, anyone who can reach port 5055 can claim the admin account. Finish it right after you deploy.

### Transmission configuration

See [Configuring Transmission on k3s](base/transmission/README.md) for peer-port forwarding, persistent settings, per-torrent seeding policies and bandwidth tuning.

### k3s node IP

If the machine gets its address from DHCP or has more than one network interface, see [Pin the k3s node IP](docs/k3s-node-ip.md). Otherwise an address change can make Argo CD silently stop syncing.

## How it works (WIP)

It uses [LinuxServers](https://www.linuxserver.io/our-images/) images. Seerr uses its official image because LinuxServer doesn't publish one.

It uses a `hostPath` volume to store configuration and media files. It defaults to the `/opt/htpc` directory

```bash
/opt/htpc
├── bazarr
├── downloads
├── jellyfin
├── prowlarr
├── readarr
├── media
│   ├── movies
│   ├── books
│   └── tv
├── radarr
├── seerr
├── sonarr
└── transmission
```
