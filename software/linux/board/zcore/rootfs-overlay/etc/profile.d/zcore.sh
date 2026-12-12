# UART terminals cannot negotiate their size. Override these with stty if needed.
stty rows 24 cols 80 2>/dev/null
export TERM=xterm-256color
export EDITOR=nano
