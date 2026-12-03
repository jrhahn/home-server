#!/usr/bin/env bash
#
# Write the UUID and token each Forgejo Actions runner connects with
# (server.forgejo.actions.secretsDir/<instance>/{uuid,token}).
#
#   create-forgejo-runner-credentials.sh [instance...]
#
# Instances are `default` (the default when none are given) and each label of
# server.forgejo.actions.deviceRunners. For each one that has no credentials
# yet, the script
#
#   - takes them over from the runner the gitea-actions-runner module
#     registered before NixOS 26.11 (/var/lib/gitea-runner/<instance>/.runner),
#     so Forgejo keeps seeing the same runner, or
#   - registers a new global runner with a fresh shared secret.
#
# Existing credentials are left alone; delete the instance's directory to
# replace them. Then: sudo nixos-rebuild switch ...
set -euo pipefail

secrets_dir="/var/lib/secrets/forgejo-runner"
old_state="/var/lib/private/gitea-runner"
work_path="/srv/forgejo"
config="${work_path}/custom/conf/app.ini"

if [[ $# -eq 0 ]]; then
  set -- default
fi

# forgejo-runner's create-runner-file derives the UUID from the first 16
# characters of the secret, taken as raw bytes; the token is the secret itself.
uuid_from_secret() {
  local hex
  hex="$(printf '%s' "${1:0:16}" | od -An -tx1 | tr -d ' \n')"
  printf '%s-%s-%s-%s-%s' "${hex:0:8}" "${hex:8:4}" "${hex:12:4}" "${hex:16:4}" "${hex:20:12}"
}

write_credentials() {
  local dir="$1" uuid="$2" token="$3"
  sudo install -d -m 0700 -o root -g root "${dir}"
  printf '%s' "${uuid}" | sudo install -m 0600 -o root -g root /dev/stdin "${dir}/uuid"
  printf '%s' "${token}" | sudo install -m 0600 -o root -g root /dev/stdin "${dir}/token"
}

sudo install -d -m 0750 -o root -g root /var/lib/secrets
sudo install -d -m 0700 -o root -g root "${secrets_dir}"

for instance in "$@"; do
  dir="${secrets_dir}/${instance}"
  runner_file="${old_state}/${instance}/.runner"

  if sudo test -s "${dir}/uuid" && sudo test -s "${dir}/token"; then
    echo "${instance}: credentials exist, left alone"
  elif sudo test -s "${runner_file}"; then
    uuid="$(sudo jq -er .uuid "${runner_file}")"
    token="$(sudo jq -er .token "${runner_file}")"
    write_credentials "${dir}" "${uuid}" "${token}"
    echo "${instance}: took over runner ${uuid} from ${runner_file}"
  else
    if [[ "${instance}" == default ]]; then
      name="$(hostname)"
    else
      name="$(hostname)-${instance}"
    fi
    secret="$(sudo -u forgejo forgejo --config "${config}" --work-path "${work_path}" \
      forgejo-cli actions generate-secret)"
    printf '%s' "${secret}" | sudo -u forgejo forgejo --config "${config}" --work-path "${work_path}" \
      forgejo-cli actions register --name "${name}" --secret-stdin
    uuid="$(uuid_from_secret "${secret}")"
    write_credentials "${dir}" "${uuid}" "${secret}"
    echo "${instance}: registered new runner ${name} (${uuid})"
  fi
done

echo "Now: sudo nixos-rebuild switch ..."
