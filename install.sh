#!/usr/bin/env bash
# Instala o lenswall para o usuário atual (nada de sudo, nada fora do seu $HOME).
#   ./install.sh                instala tudo: scripts, visualizador, detector (venv + modelo), script do KWin
#   ./install.sh --skip-deps    não cria o venv nem baixa o modelo de rosto (útil em teste)
#   ./install.sh --no-kwin      não mexe no KWin (nem liga o script, nem recarrega)
# Para testar sem tocar na sua máquina:  HOME=/tmp/casa-falsa ./install.sh --skip-deps --no-kwin
set -euo pipefail

deps=yes; kwin=yes
for a in "$@"; do
    case "$a" in
        --skip-deps) deps=no ;;
        --no-kwin) kwin=no ;;
        -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
        *) echo "opção desconhecida: $a" >&2; exit 2 ;;
    esac
done

raiz=$(cd "$(dirname "$0")" && pwd)
bin="$HOME/.local/bin"
share="$HOME/.local/share/parede"
kwindir="$HOME/.local/share/kwin/scripts/parede"
units="$HOME/.config/systemd/user"
estado="$HOME/.local/state/parede"
modelo_url="https://github.com/opencv/opencv_zoo/raw/main/models/face_detection_yunet/face_detection_yunet_2023mar.onnx"

mkdir -p "$bin" "$share" "$kwindir/contents/code" "$units" "$estado"

echo "→ scripts em $bin"
for f in parede parede-captura parede-rosto parede-vigia; do install -m 755 "$raiz/bin/$f" "$bin/$f"; done
echo "→ visualizador em $share"
install -m 644 "$raiz/share/replicas.qml" "$share/replicas.qml"
install -m 644 "$raiz/share/cor.frag.qsb" "$share/cor.frag.qsb"
echo "→ unidades systemd em $units (o vigia fica desligado: ligue com systemctl --user enable --now parede-vigia)"
install -m 644 "$raiz"/systemd/*.service "$units/"
command -v systemctl >/dev/null && systemctl --user daemon-reload 2>/dev/null || true

if [ "$deps" = yes ]; then
    echo "→ detector de rosto: venv com OpenCV em $share/env e o modelo YuNet"
    if [ ! -x "$share/env/bin/python" ]; then
        if command -v uv >/dev/null; then uv venv "$share/env"; else python3 -m venv "$share/env"; fi
    fi
    if command -v uv >/dev/null; then VIRTUAL_ENV="$share/env" uv pip install opencv-python-headless
    else "$share/env/bin/pip" install opencv-python-headless; fi
    [ -s "$share/yunet.onnx" ] || curl -fsSL -o "$share/yunet.onnx" "$modelo_url"
fi
# o detector roda no python do venv; reinstalar com --skip-deps não pode devolver o python do sistema (sem OpenCV, o detector morre calado)
[ -x "$share/env/bin/python" ] && sed -i "1s|.*|#!$share/env/bin/python|" "$bin/parede-rosto"

if [ "$kwin" = yes ]; then
    echo "→ script do KWin em $kwindir"
    install -m 644 "$raiz/kwin/parede/metadata.json" "$kwindir/metadata.json"
    install -m 644 "$raiz/kwin/parede/contents/code/main.js" "$kwindir/contents/code/main.js"
    kwriteconfig6 --file kwinrc --group Plugins --key paredeEnabled true
    qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript parede >/dev/null 2>&1 || true
    qdbus6 org.kde.KWin /KWin org.kde.KWin.reconfigure >/dev/null 2>&1 || true
fi

echo
echo "Dependências do sistema (confira): python-gobject, python-dbus, qt6-declarative (qml6), kpipewire,"
echo "xdg-desktop-portal-kde, tesseract + tesseract-data-por, socat; e mpv + yt-dlp só para o espelho de reserva."
for c in qml6 tesseract socat mpv yt-dlp; do command -v "$c" >/dev/null || echo "  faltando: $c"; done
echo "Pronto. Abra um vídeo e rode:  parede replicas"
