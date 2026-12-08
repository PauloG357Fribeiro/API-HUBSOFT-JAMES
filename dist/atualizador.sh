#!/bin/sh
# Atualizador da extensao HubAuto para Linux (mesma logica do atualizador.bat do Windows).
# Rode de dentro da pasta da extensao (a que esta carregada no Chrome):  ./Atualizador-linux   ou   sh atualizador.sh
#
# O raw.githubusercontent.com guarda cada URL por 5 minutos num CDN e IGNORA o que vem depois do "?".
# Por isso a versao NAO e lida de ".../main/...": o numero do commit mais recente vem de uma consulta que o
# GitHub nunca guarda em cache, e cada arquivo e baixado pela URL desse commit (que nunca muda, entao nunca fica velha).
# So aplica depois de baixar TUDO; o manifest.json entra por ultimo.

set -u

REPO="PauloG357Fribeiro/API-HUBSOFT-JAMES"
RAW_URL="https://raw.githubusercontent.com/$REPO"
# Arquivos da extensao (o manifest.json e tratado a parte e entra por ultimo)
ARQUIVOS="content.js hubsoft_auto.js content.css background.js icon.png novidades.json"

DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd) || { echo "ERRO: nao consegui achar a pasta deste arquivo."; exit 1; }
SELF="$DIR/$(basename "$0")"
cd "$DIR" || exit 1

# ---------- download (curl, ou wget se nao houver curl) ----------
# baixar URL DESTINO ; devolve diferente de zero se falhar (HTTP de erro, rede, sem curl/wget)
baixar() {
    if command -v curl >/dev/null 2>&1; then
        curl -fsS --connect-timeout 15 --max-time 90 --retry 2 -H "Cache-Control: no-cache, no-store" -H "Pragma: no-cache" -o "$2" "$1"
    elif command -v wget >/dev/null 2>&1; then
        wget -q -T 30 --header "Cache-Control: no-cache" --header "Pragma: no-cache" -O "$2" "$1"
    else
        echo "ERRO: instale o curl ou o wget (ex.: sudo apt install curl)." >&2
        return 127
    fi
}

# ---------- limpeza: apaga temporarios e downloads incompletos ----------
limpar() {
    rm -f temp_refs.txt temp_api.json temp_manifest.json atualizador_novo.sh
    for f in $ARQUIVOS; do rm -f "temp_$f"; done
}

pausar() {
    # so pergunta quando ha um terminal de verdade (duplo clique); em script/cron termina direto
    if [ -t 0 ] && [ -z "${HUBAUTO_SEM_PAUSA:-}" ]; then
        printf '\nPressione Enter para fechar...'
        read -r _ || true
    fi
}

sair() {
    limpar
    pausar
    exit "$1"
}

trap 'limpar' EXIT
trap 'limpar; exit 130' INT TERM HUP

limpar

# versao a partir de um manifest.json (sem depender de jq); tira CR de arquivo vindo do Windows
ler_versao() {
    sed -n 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$1" | tr -d '\r' | head -n 1
}

# SHA valido = exatamente 40 caracteres hexadecimais
sha_valido() {
    [ "${#1}" -eq 40 ] || return 1
    case "$1" in *[!0-9a-f]*) return 1 ;; esac
    return 0
}

echo "============================================"
echo "  ATUALIZADOR DA EXTENSAO HUBSOFT (LINUX)"
echo "============================================"
echo
echo "[1/3] Verificando atualizacoes no GitHub..."

# ---------- versao instalada ----------
if [ ! -f manifest.json ]; then
    echo "ERRO: manifest.json nao encontrado em $DIR"
    echo "Rode este arquivo de dentro da pasta da extensao."
    sair 1
fi
LOCAL_VER=$(ler_versao manifest.json)

# ---------- commit mais recente (sem cache) ----------
T="$(date +%s)$$"
SHA=""
# 1a fonte: lista de referencias do proprio git (sem cache e sem limite de consultas).
# Linha util: "<4 hex de tamanho><sha de 40 hex> refs/heads/main"; o tr tira os bytes nulos da linha do HEAD.
if baixar "https://github.com/$REPO.git/info/refs?service=git-upload-pack&t=$T" temp_refs.txt 2>/dev/null; then
    SHA=$(tr -d '\000' < temp_refs.txt | sed -n 's/^.*\([0-9a-f]\{40\}\) refs\/heads\/main$/\1/p' | head -n 1)
fi
# 2a fonte (reserva): API do GitHub (limite de 60 consultas por hora por rede); o primeiro "sha" do JSON e o do commit
if ! sha_valido "$SHA"; then
    SHA=""
    if baixar "https://api.github.com/repos/$REPO/commits/main?t=$T" temp_api.json 2>/dev/null; then
        SHA=$(sed -n 's/^ *"sha": *"\([0-9a-f]\{40\}\)".*/\1/p' temp_api.json | head -n 1)
    fi
fi

if sha_valido "$SHA"; then
    BASE="$RAW_URL/$SHA/dist"
    echo "    Commit mais recente: $(printf '%s' "$SHA" | cut -c1-7)"
else
    # Ultimo recurso: caminho do CDN (pode mostrar uma versao de ate 5 minutos atras)
    BASE="$RAW_URL/main/dist"
    echo "    AVISO: nao consegui consultar o commit mais recente."
    echo "           Usando o caminho comum, que pode estar ate 5 minutos atrasado."
fi

# ---------- versao publicada ----------
if ! baixar "$BASE/manifest.json" temp_manifest.json; then
    echo
    echo "ERRO: nao foi possivel baixar o manifest do GitHub."
    echo "Verifique sua internet e tente de novo."
    sair 1
fi

REMOTE_VER=$(ler_versao temp_manifest.json)

# Sem versao remota valida, NAO mexe em nada
if [ -z "$REMOTE_VER" ]; then
    echo
    echo "ERRO: o arquivo baixado nao parece um manifest valido."
    echo "Nada foi alterado. Avise o Paulo."
    sair 1
fi

echo "    Versao instalada: $LOCAL_VER"
echo "    Versao no GitHub: $REMOTE_VER"
echo

if [ "$LOCAL_VER" = "$REMOTE_VER" ]; then
    echo "[2/3] A extensao ja esta atualizada. Nenhuma acao necessaria."
    sair 0
fi

echo "[2/3] Nova versao encontrada. Baixando arquivos..."

# ---------- baixa TUDO em temporarios antes de aplicar ----------
FALHOU=0
for f in $ARQUIVOS; do
    if ! baixar "$BASE/$f" "temp_$f"; then
        echo "    AVISO: falha ao baixar $f"
        FALHOU=1
    elif [ ! -s "temp_$f" ]; then
        echo "    AVISO: $f veio vazio"
        FALHOU=1
    fi
done

if [ "$FALHOU" = "1" ]; then
    echo
    echo "ERRO: algum arquivo nao pode ser baixado."
    echo "Nada foi alterado, sua extensao continua funcionando."
    echo "Tente de novo em alguns minutos."
    sair 1
fi

# ---------- baixa a versao nova deste proprio atualizador (nao fatal) ----------
# Fica em arquivo separado e so e trocado no FINAL; so vale se for um script sh com sintaxe valida.
SELF_UPDATE=0
if baixar "$BASE/atualizador.sh" atualizador_novo.sh 2>/dev/null \
    && [ -s atualizador_novo.sh ] \
    && head -n 1 atualizador_novo.sh | grep -q '^#!/bin/sh' \
    && sh -n atualizador_novo.sh 2>/dev/null; then
    if command -v cmp >/dev/null 2>&1 && cmp -s "$SELF" atualizador_novo.sh; then
        rm -f atualizador_novo.sh
    else
        SELF_UPDATE=1
    fi
else
    rm -f atualizador_novo.sh
    echo "    AVISO: nao foi possivel baixar a nova versao do atualizador."
    echo "           A extensao sera atualizada normalmente."
fi

# ---------- so agora aplica; manifest por ultimo ----------
APLICOU=1
for f in $ARQUIVOS; do
    mv -f "temp_$f" "$f" || APLICOU=0
done
mv -f temp_manifest.json manifest.json || APLICOU=0

if [ "$APLICOU" != "1" ]; then
    echo
    echo "ERRO: nao consegui gravar os arquivos nesta pasta (permissao?)."
    echo "Confira se a pasta pertence ao seu usuario e rode de novo."
    sair 1
fi

echo
echo "[3/3] Atualizacao concluida. Versao $REMOTE_VER instalada."

if [ "$SELF_UPDATE" = "1" ]; then
    # mv por cima troca o arquivo inteiro (o sh que esta rodando continua lendo o antigo, sem problema)
    if chmod +x atualizador_novo.sh 2>/dev/null && mv -f atualizador_novo.sh "$SELF" 2>/dev/null; then
        echo "    O proprio atualizador tambem foi atualizado."
    else
        rm -f atualizador_novo.sh
    fi
fi

echo
echo "======================================================="
echo " PRONTO. Abra chrome://extensions e clique no botao de"
echo " recarregar (seta circular) na extensao HubAuto. Depois"
echo " volte para a aba do James e clique em"
echo " \"JA ATUALIZEI, TENTAR DE NOVO\" se a janela aparecer."
echo "======================================================="

sair 0
