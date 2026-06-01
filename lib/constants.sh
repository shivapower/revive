#!/bin/bash
#
# VPN Monitor Constants
# Shared constants used across multiple modules
#

# Connection states (from ExpressVPN documentation)
# Protection: only declare if not already set (allows multiple sourcing)
[[ -v STATE_DISCONNECTED ]] || readonly STATE_DISCONNECTED="Disconnected"
[[ -v STATE_CONNECTING ]] || readonly STATE_CONNECTING="Connecting"
[[ -v STATE_CONNECTED ]] || readonly STATE_CONNECTED="Connected"
[[ -v STATE_INTERRUPTED ]] || readonly STATE_INTERRUPTED="Interrupted"
[[ -v STATE_RECONNECTING ]] || readonly STATE_RECONNECTING="Reconnecting"
[[ -v STATE_DISCONNECTING_TO_RECONNECT ]] || readonly STATE_DISCONNECTING_TO_RECONNECT="DisconnectingToReconnect"
[[ -v STATE_DISCONNECTING ]] || readonly STATE_DISCONNECTING="Disconnecting"
[[ -v STATE_UNKNOWN ]] || readonly STATE_UNKNOWN="Unknown"

# Composite pattern for matching all known states
[[ -v STATE_ALL_PATTERN ]] || readonly STATE_ALL_PATTERN="^($STATE_DISCONNECTED|$STATE_CONNECTING|$STATE_CONNECTED|$STATE_INTERRUPTED|$STATE_RECONNECTING|$STATE_DISCONNECTING_TO_RECONNECT|$STATE_DISCONNECTED)$"
