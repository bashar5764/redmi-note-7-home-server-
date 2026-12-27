# Offer lavender-setup on first interactive SSH login until setup completes
if [ -n "${SSH_CONNECTION:-}" ] && [ -t 0 ] && [ ! -f /var/lib/lavender/setup-complete ]; then
  printf '\n[Lavender Home Server] First-boot setup has not been completed yet.\n'
  printf 'Run: sudo lavender-setup\n\n'
fi
