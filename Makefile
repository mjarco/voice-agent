# Workspace root Makefile — voice-agent is a pub workspace (see pubspec.yaml).
# The app and its targets live in apps/voice_agent; this delegates there so the
# workspace's documented commands keep working, e.g.
#   make -C projects/voice-agent verify
# Run a target against the app:  make <target>   (forwarded to apps/voice_agent)
APP := apps/voice_agent

# Forward any goal to the app's Makefile. `make` with no goal runs `make` there.
.DEFAULT_GOAL := _default
_default:
	@$(MAKE) --no-print-directory -C $(APP)

# Match any explicit target and forward it.
%:
	@$(MAKE) --no-print-directory -C $(APP) $@
