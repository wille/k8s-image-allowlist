{{/*
CEL for the pod spec of an object, given "object" or "oldObject": a Pod's own spec,
a CronJob's job template, otherwise the workload's pod template. dyn() keeps the type
checker from flagging, say, jobTemplate as missing on a Deployment: each branch only
runs for its own kind.
*/}}
{{- define "image-allowlist.podSpec" -}}
(dyn({{ . }}).kind == 'Pod' ? dyn({{ . }}).spec : dyn({{ . }}).kind == 'CronJob' ? dyn({{ . }}).spec.jobTemplate.spec.template.spec : dyn({{ . }}).spec.template.spec)
{{- end -}}

{{/*
CEL that maps a list of image strings to their normalised form, so they compare with
the fully qualified entries in the values: a name without a registry host gets
docker.io/, docker.io/ becomes index.docker.io/, and an official image (one path
segment on Docker Hub) gets library/. So redis, docker.io/redis and
index.docker.io/redis all become index.docker.io/library/redis. The tag and digest
stay on; the match checks what follows the repository.
*/}}
{{- define "image-allowlist.normalise" -}}
{{ . }}.map(i, i.contains('/') && (i.split('/')[0].contains('.') || i.split('/')[0].contains(':') || i.split('/')[0] == 'localhost') ? i : 'docker.io/' + i).map(i, i.startsWith('docker.io/') ? 'index.docker.io/' + i.substring(10) : i).map(i, i.startsWith('index.docker.io/') && i.split('/').size() == 2 ? 'index.docker.io/library/' + i.substring(16) : i)
{{- end -}}

{{/*
CEL: true when image i is not covered by any entry of the list in variable v. An entry
covers the repository itself at any tag or digest; one ending in / covers everything
under it.
*/}}
{{- define "image-allowlist.denied" -}}
!variables.{{ . }}.exists(r, i == r || i.startsWith(r + ':') || i.startsWith(r + '@') || (r.endsWith('/') && i.startsWith(r)))
{{- end -}}

{{/*
namespace -> the repositories it may run (its own plus commonRepositories), and the
names of the namespaces in each mode.
*/}}
{{- define "image-allowlist.lists" -}}
{{- $lists := dict -}}
{{- range $name, $ns := .Values.namespaces -}}
{{- $_ := set $lists $name (concat ($ns.repositories | default list) ($.Values.commonRepositories | default list) | uniq | sortAlpha) -}}
{{- end -}}
{{- toJson $lists -}}
{{- end -}}

{{- define "image-allowlist.namespacesInMode" -}}
{{- $mode := .mode -}}
{{- $names := list -}}
{{- range $name, $ns := .root.Values.namespaces -}}
{{- if eq (($ns | default dict).mode | default $.root.Values.mode) $mode -}}
{{- $names = append $names $name -}}
{{- end -}}
{{- end -}}
{{- toJson $names -}}
{{- end -}}
