{{- define "ml-service.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else if contains .Chart.Name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name .Chart.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{- define "ml-service.selectorLabels" -}}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "ml-service.labels" -}}
{{ include "ml-service.selectorLabels" . }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version }}
app.kubernetes.io/version: {{ .Values.image.tag | default .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}

{{/* Pod template: спільний для Deployment і Rollout */}}
{{- define "ml-service.podTemplate" -}}
metadata:
  labels:
    {{- include "ml-service.selectorLabels" . | nindent 4 }}
  annotations:
    {{- if not .Values.rollout.enabled }}
    # під змінює хеш при зміні конфігу -> автоматичний rollout
    checksum/config: {{ include (print .Template.BasePath "/configmap.yaml") . | sha256sum }}
    {{- end }}
    prometheus.io/port: {{ .Values.containerPort | quote }}
    {{- with .Values.podAnnotations }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
spec:
  {{- with .Values.imagePullSecrets }}
  imagePullSecrets:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  containers:
    - name: {{ .Chart.Name }}
      image: "{{ .Values.image.repository }}:{{ .Values.image.tag | default .Chart.AppVersion }}"
      imagePullPolicy: {{ .Values.image.pullPolicy }}
      ports:
        - name: http
          containerPort: {{ .Values.containerPort }}
      {{- if .Values.rollout.enabled }}
      env:
        {{- range $k, $v := .Values.env }}
        - name: {{ $k }}
          value: {{ $v | quote }}
        {{- end }}
      {{- else }}
      envFrom:
        - configMapRef:
            name: {{ include "ml-service.fullname" . }}
      {{- end }}
      resources:
        {{- toYaml .Values.resources | nindent 8 }}
      startupProbe:
        httpGet: {path: {{ .Values.probes.startupPath }}, port: http}
        periodSeconds: 2
        failureThreshold: {{ .Values.probes.startupFailureThreshold }}
      readinessProbe:
        httpGet: {path: {{ .Values.probes.readinessPath }}, port: http}
        periodSeconds: 5
      livenessProbe:
        httpGet: {path: {{ .Values.probes.livenessPath }}, port: http}
        periodSeconds: 10
        failureThreshold: 3
      securityContext:
        runAsNonRoot: true
        allowPrivilegeEscalation: false
{{- end -}}
