# DWA virtual host

This repository owns its Nginx templates and an explicitly dispatched deployment. Merging this change does not deploy to DWA. It preserves the existing Nginx destination, hostnames (pracowniaterapii.com.pl, www.pracowniaterapii.com.pl, pracowniaterapii.w.korzec-it.pl) and certificate lineage. It never copies private keys into Git.

## One-time operator preparation

1. Configure the GitHub Actions `dwa` environment for trusted `main` only and, where supported, required reviewers. Set `SERVER_HOST`, `SERVER_USER` and optionally `SERVER_SSH_PORT` as environment variables. Add the deployment private key and independently verified host key as environment secrets `SERVER_SSH_PRIVATE_KEY` and `SERVER_SSH_KNOWN_HOSTS`.
2. On DWA, create `/projects/dwa-vhosts/pracowniaterapii/deploy` writable by the trusted deployment account only. Review `deploy/dwa-vhost.sudoers`, set the account to match the deployment account if different, and install the project-specific drop-in as root, validating with `visudo` before and after the install. Only trusted deployment maintainers may write the staging directory; Nginx loads the staged configuration as root.
3. Keep existing Certbot renewals and the ACME webroot intact. The site's GitHub Pages workflow remains independent.
4. First verify the old Terminy pipeline is no longer writing this host, then dispatch **Deploy DWA virtual host** from `main`. Do not run both controllers for the same host concurrently. Verify HTTP(S), certificate coverage and host contents. If the run fails after replacing the vhost, the host script restores the previous file and reloads Nginx; keep the prior Terminy deployment available until cutover is validated.

Do not switch the old deploy workflow back on while this controller is active. The old host files and live vhosts are not removed by these repository changes.
