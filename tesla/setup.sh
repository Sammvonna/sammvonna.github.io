#!/bin/bash
# Koppelt je Tesla aan het batterij-taakje op deze Mac. Run met: bash <(curl -fsSL https://sammvonna.github.io/tesla/setup.sh)
set -e
D="$HOME/.batterij"; mkdir -p "$D"; chmod 700 "$D"
AUD=https://fleet-api.prd.eu.vn.cloud.tesla.com
TOK=https://fleet-auth.prd.vn.cloud.tesla.com/oauth2/v3/token
RED=https://sammvonna.github.io/tesla/callback
val(){ grep -o "\"$1\":\"[^\"]*\"" | head -1 | cut -d'"' -f4; }
read -r -p "Client ID: " CID
read -r -s -p "Client Secret (je ziet niets tijdens het plakken): " CS; echo
CID=$(printf %s "$CID" | tr -d '[:space:]'); CS=$(printf %s "$CS" | tr -d '[:space:]')
echo "(Secret ontvangen: ${#CS} tekens)"
PR=$(curl -s -X POST "$TOK" --data-urlencode grant_type=client_credentials --data-urlencode client_id="$CID" --data-urlencode client_secret="$CS" --data-urlencode "scope=openid vehicle_device_data" --data-urlencode audience="$AUD")
PT=$(printf %s "$PR" | val access_token)
[ -n "$PT" ] || { echo "Tesla weigert de Client ID of het Secret. Antwoord van Tesla:"; printf %s "$PR" | head -c 400; echo; exit 1; }
echo "Registreren bij Tesla..."; curl -s -X POST "$AUD/api/1/partner_accounts" -H "Authorization: Bearer $PT" -H 'Content-Type: application/json' -d '{"domain":"sammvonna.github.io"}' | head -c 300; echo
open "https://auth.tesla.com/oauth2/v3/authorize?response_type=code&client_id=$CID&redirect_uri=https%3A%2F%2Fsammvonna.github.io%2Ftesla%2Fcallback&scope=openid%20offline_access%20vehicle_device_data&state=samm&prompt_missing_scopes=true"
read -r -p "Log in bij Tesla in je browser en plak hier de code van de pagina: " CODE
CODE=$(printf %s "$CODE" | tr -d '[:space:]')
RR=$(curl -s -X POST "$TOK" --data-urlencode grant_type=authorization_code --data-urlencode client_id="$CID" --data-urlencode client_secret="$CS" --data-urlencode code="$CODE" --data-urlencode audience="$AUD" --data-urlencode redirect_uri="$RED")
RT=$(printf %s "$RR" | val refresh_token)
[ -n "$RT" ] || { echo "Inloggen mislukt. Antwoord van Tesla:"; printf %s "$RR" | head -c 400; echo; exit 1; }
umask 077
printf 'CID=%q\n' "$CID" > "$D/tesla.env"; printf '%s' "$RT" > "$D/tesla.refresh"
cat > "$D/tesla.sh" <<'EOF'
#!/bin/bash
D="$HOME/.batterij"; [ -f "$D/tesla.env" ] || exit 0; . "$D/tesla.env"
now=$(date +%s); last=$(cat "$D/tesla.last" 2>/dev/null || echo 0); [ $((now-last)) -lt 1800 ] && exit 0; echo "$now" > "$D/tesla.last"
AUD=https://fleet-api.prd.eu.vn.cloud.tesla.com; TOK=https://fleet-auth.prd.vn.cloud.tesla.com/oauth2/v3/token
val(){ grep -o "\"$1\":\"[^\"]*\"" | head -1 | cut -d'"' -f4; }
R=$(curl -s -m 30 -X POST "$TOK" -d grant_type=refresh_token -d client_id="$CID" -d refresh_token="$(cat "$D/tesla.refresh")")
AT=$(printf %s "$R" | val access_token); NR=$(printf %s "$R" | val refresh_token)
[ -n "$AT" ] || exit 0; [ -n "$NR" ] && (umask 077; printf %s "$NR" > "$D/tesla.refresh")
V=$(curl -s -m 30 "$AUD/api/1/vehicles" -H "Authorization: Bearer $AT")
VIN=$(printf %s "$V" | val vin); ST=$(printf %s "$V" | val state)
[ -n "$VIN" ] && [ "$ST" = online ] || exit 0
C=$(curl -s -m 30 "$AUD/api/1/vehicles/$VIN/vehicle_data?endpoints=charge_state" -H "Authorization: Bearer $AT")
L=$(printf %s "$C" | grep -o '"battery_level":[0-9]*' | head -1 | cut -d: -f2); CH=$(printf %s "$C" | val charging_state)
[ -n "$L" ] || exit 0; s='-'; [ "$CH" = Charging ] && s='+'
printf '%s %s %s\n' "$L" "$s" "$now" > "$D/tesla.txt"
EOF
chmod +x "$D/tesla.sh"
B="$D/batterij.sh"
if ! grep -q tesla.sh "$B"; then
  /usr/bin/sed -i '' 's|^mkdir -p "\$OUTDIR"$|"$HOME/.batterij/tesla.sh"; if [ -f "$HOME/.batterij/tesla.txt" ]; then read TL TS TT < "$HOME/.batterij/tesla.txt"; TJ=$(printf "{\\"device\\":\\"Tesla\\",\\"level\\":%s,\\"status\\":\\"%s\\",\\"update\\":%s}" "$TL" "$TS" $(( (TT-$(date +%s))/60 ))); case "$J" in *\\{*) J="${J%]*},$TJ]";; *) J="[$TJ]";; esac; fi\nmkdir -p "$OUTDIR"|' "$B"
fi
rm -f "$D/tesla.last"; "$D/tesla.sh"; [ -f "$D/tesla.txt" ] && echo "Tesla: $(cut -d' ' -f1 "$D/tesla.txt")%" || echo "Tesla slaapt of is offline; hij verschijnt zodra hij wakker is."
bash "$B"; echo "Klaar. Het dashboard toont de Tesla binnen 5 minuten."
