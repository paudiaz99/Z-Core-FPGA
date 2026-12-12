#!/bin/sh
# Generate the Intel-licensed ADC1 command/response core for onboard A1/A2
# (ADC1 channels 2 and 3; A0 is not used).
set -eu
quartus_root=${1:-${QUARTUS_ROOT:-}}
project_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
if [ -n "$quartus_root" ]; then
    ipgen=$quartus_root/sopc_builder/bin/ip-generate
else
    ipgen=$(command -v ip-generate) || { echo "set QUARTUS_ROOT or pass the Quartus directory" >&2; exit 1; }
fi
exec "$ipgen" \
    --component-name=altera_modular_adc \
    --output-directory="$project_root/rtl/touch_adc_ip" \
    --output-name=zcore_adc_ip --file-set=QUARTUS_SYNTH --standard-reports \
    --part=10M50DAF484C7G --component-parameter=CORE_VAR=3 \
    --component-parameter=use_ch2=true --component-parameter=use_ch3=true \
    --component-parameter=clkdiv=2 --component-parameter=refsel=0 \
    --component-parameter=CLOCK_FREQ=50000000
