@echo off
setlocal enabledelayedexpansion
title Atualizador da Extensao HubSoft
cd /d "%~dp0"

echo ============================================
echo   ATUALIZADOR DA EXTENSAO HUBSOFT
echo ============================================
echo.
echo [1/3] Verificando atualizacoes no GitHub...

set SELF_UPDATE=0

:: Repositorio publico (sem token). Os arquivos ficam dentro da pasta dist/
set REPO=PauloG357Fribeiro/API-HUBSOFT-JAMES
set RAW_URL=https://raw.githubusercontent.com/%REPO%

:: Arquivos da extensao (o manifest.json e tratado a parte e entra por ultimo)
set ARQUIVOS=content.js hubsoft_auto.js content.css background.js icon.png novidades.json

:: -f  = falha de verdade em erro HTTP (nao grava pagina de erro dentro do arquivo)
:: -sS = silencioso, mas mostra a mensagem se der erro
:: raw.githubusercontent.com guarda cada URL por 5 minutos num CDN e IGNORA o que vai depois do "?"
:: (um ?t=aleatorio nao fura esse cache). Por isso a versao NAO e lida de ".../main/..." e sim do
:: COMMIT mais recente: o numero do commit vem de uma consulta que o GitHub nunca guarda em cache, e
:: cada arquivo e baixado pela URL desse commit (que nunca muda, entao nunca fica velha).
set CURL=curl -fsS --connect-timeout 15 --max-time 90 --retry 2 -H "Cache-Control: no-cache, no-store" -H "Pragma: no-cache"

:: ---------- limpa qualquer sobra/cache de execucoes anteriores ----------
call :limpar

:: ---------- versao instalada ----------
if not exist manifest.json (
    echo ERRO: manifest.json nao encontrado.
    echo Rode este arquivo de dentro da pasta da extensao.
    goto fim
)

for /f "tokens=2 delims=:," %%a in ('findstr /c:"\"version\"" manifest.json') do set LOCAL_VER=%%a
set LOCAL_VER=%LOCAL_VER:"=%
set LOCAL_VER=%LOCAL_VER: =%
:: Remove carriage return (\r) que pode vir de arquivos gerados no Linux/Mac
:: e que torna a comparacao de string falsa mesmo com versoes iguais.
for /f "delims=" %%a in ("%LOCAL_VER%") do set LOCAL_VER=%%a

:: ---------- commit mais recente (sem cache) ----------
set SHA=
set LINHA=
:: 1a fonte: lista de referencias do proprio git (sem cache e sem limite de consultas)
%CURL% -o temp_refs.txt "https://github.com/%REPO%.git/info/refs?service=git-upload-pack&t=%RANDOM%%RANDOM%" 2>nul
if not errorlevel 1 (
    for /f "tokens=1" %%a in ('findstr /r /c:" refs/heads/main$" temp_refs.txt 2^>nul') do set LINHA=%%a
    if defined LINHA set SHA=!LINHA:~4,40!
)
call :validar_sha
:: 2a fonte (reserva): API do GitHub (limite de 60 consultas por hora por rede)
if not "!SHA_OK!"=="1" (
    set SHA=
    %CURL% -H "Accept: application/vnd.github.sha" -o temp_sha.txt "https://api.github.com/repos/%REPO%/commits/main?t=%RANDOM%%RANDOM%" 2>nul
    if not errorlevel 1 set /p SHA=<temp_sha.txt
    call :validar_sha
)

if "!SHA_OK!"=="1" (
    set BASE=%RAW_URL%/!SHA!/dist
    echo     Commit mais recente: !SHA:~0,7!
) else (
    rem Ultimo recurso: caminho do CDN (pode mostrar uma versao de ate 5 minutos atras)
    set BASE=%RAW_URL%/main/dist
    echo     AVISO: nao consegui consultar o commit mais recente.
    echo            Usando o caminho comum, que pode estar ate 5 minutos atrasado.
)

:: ---------- versao publicada ----------
%CURL% -o temp_manifest.json "!BASE!/manifest.json"
if errorlevel 1 (
    echo.
    echo ERRO: nao foi possivel baixar o manifest do GitHub.
    echo Verifique sua internet e tente de novo.
    goto fim
)

set REMOTE_VER=
for /f "tokens=2 delims=:," %%a in ('findstr /c:"\"version\"" temp_manifest.json') do set REMOTE_VER=%%a
set REMOTE_VER=%REMOTE_VER:"=%
set REMOTE_VER=%REMOTE_VER: =%
:: Remove \r do valor remoto (arquivos do GitHub podem ter terminacao Unix)
for /f "delims=" %%a in ("%REMOTE_VER%") do set REMOTE_VER=%%a

:: Sem versao remota valida, NAO mexe em nada
if "%REMOTE_VER%"=="" (
    echo.
    echo ERRO: o arquivo baixado nao parece um manifest valido.
    echo Nada foi alterado. Avise o Paulo.
    goto fim
)

echo     Versao instalada: %LOCAL_VER%
echo     Versao no GitHub: %REMOTE_VER%
echo.

if "%LOCAL_VER%"=="%REMOTE_VER%" (
    echo [2/3] A extensao ja esta atualizada. Nenhuma acao necessaria.
    call :atualizar_exe
    goto fim
)

echo [2/3] Nova versao encontrada. Baixando arquivos...

:: ---------- baixa TUDO em temporarios antes de aplicar ----------
set FALHOU=0

for %%F in (%ARQUIVOS%) do (
    %CURL% -o "temp_%%F" "!BASE!/%%F"
    if errorlevel 1 (
        echo     AVISO: falha ao baixar %%F
        set FALHOU=1
    ) else (
        rem arquivo vazio = download quebrado
        for %%S in ("temp_%%F") do if %%~zS==0 (
            echo     AVISO: %%F veio vazio
            set FALHOU=1
        )
    )
)

if "!FALHOU!"=="1" (
    echo.
    echo ERRO: algum arquivo nao pode ser baixado.
    echo Nada foi alterado, sua extensao continua funcionando.
    echo Tente de novo em alguns minutos.
    goto fim
)

:: ---------- baixa a versao nova deste proprio atualizador (nao fatal) ----------
:: Fica em arquivo separado; so e trocado no FINAL (um .bat nao pode se
:: sobrescrever enquanto esta rodando, o cmd le o arquivo aos poucos).
%CURL% -o atualizador_novo.bat "!BASE!/atualizador.bat"
if errorlevel 1 (
    echo     AVISO: nao foi possivel baixar a nova versao do atualizador.
    echo            A extensao sera atualizada normalmente.
    if exist atualizador_novo.bat del atualizador_novo.bat
) else (
    findstr /c:"@echo off" atualizador_novo.bat >nul
    if errorlevel 1 (
        if exist atualizador_novo.bat del atualizador_novo.bat
    ) else (
        rem igual ao atual? entao nao precisa trocar
        fc /b "%~f0" atualizador_novo.bat >nul
        if not errorlevel 1 (
            del atualizador_novo.bat
        ) else (
            set SELF_UPDATE=1
        )
    )
)

:: ---------- so agora aplica; manifest por ultimo ----------
for %%F in (%ARQUIVOS%) do (
    move /y "temp_%%F" "%%F" >nul
)
move /y temp_manifest.json manifest.json >nul
call :atualizar_exe

echo.
echo [3/3] Atualizacao concluida. Versao %REMOTE_VER% instalada.
if "!SELF_UPDATE!"=="1" echo     O proprio atualizador tambem foi atualizado.
echo.

:: ---------- fim ----------
echo =======================================================
echo  PRONTO. Agora volte para a aba do James e clique em
echo  "JA ATUALIZEI, TENTAR DE NOVO" na janela da extensao.
echo  Ela vai recarregar sozinha.
echo =======================================================
echo.

:fim
call :limpar
echo.
pause
if "%SELF_UPDATE%"=="1" goto autoatualizar
goto :eof

:: ---------- sub-rotinas ----------
:limpar
:: apaga temporarios e downloads incompletos (o atualizador_novo.bat so e apagado se sobrou de uma rodada anterior)
for %%F in (%ARQUIVOS%) do if exist "temp_%%F" del /q "temp_%%F"
if exist temp_refs.txt del /q temp_refs.txt
if exist temp_sha.txt del /q temp_sha.txt
if exist temp_manifest.json del /q temp_manifest.json
if "%SELF_UPDATE%"=="0" if exist atualizador_novo.bat del /q atualizador_novo.bat
if exist Atualizador_novo.exe del /q Atualizador_novo.exe 2>nul
if exist Atualizador_antigo.exe del /q Atualizador_antigo.exe 2>nul
exit /b 0

:atualizar_exe
:: Troca o Atualizador.exe desta pasta pelo do GitHub (nao fatal; so se ja existir um aqui).
:: Baixado pelo curl, o arquivo nao ganha a marca "veio da internet": o SmartScreen nao barra.
:: Um .exe em execucao nao pode ser sobrescrito, mas pode ser RENOMEADO: o antigo vira Atualizador_antigo.exe
:: (apagado na proxima rodada) e o novo assume o nome.
if not exist Atualizador.exe exit /b 0
%CURL% -o Atualizador_novo.exe "!BASE!/Atualizador.exe" 2>nul
if errorlevel 1 goto exe_descartar
for %%S in (Atualizador_novo.exe) do if %%~zS LSS 50000 goto exe_descartar
findstr /b /c:"MZ" Atualizador_novo.exe >nul
if errorlevel 1 goto exe_descartar
fc /b Atualizador.exe Atualizador_novo.exe >nul
if not errorlevel 1 goto exe_descartar
if exist Atualizador_antigo.exe del /q Atualizador_antigo.exe 2>nul
move /y Atualizador.exe Atualizador_antigo.exe >nul 2>nul
if errorlevel 1 goto exe_descartar
move /y Atualizador_novo.exe Atualizador.exe >nul 2>nul
if errorlevel 1 (
    move /y Atualizador_antigo.exe Atualizador.exe >nul 2>nul
    goto exe_descartar
)
echo     O Atualizador.exe tambem foi atualizado.
exit /b 0
:exe_descartar
if exist Atualizador_novo.exe del /q Atualizador_novo.exe 2>nul
exit /b 0

:validar_sha
:: SHA_OK=1 so se !SHA! tiver exatamente 40 caracteres hexadecimais
set SHA_OK=0
if not defined SHA exit /b 0
if "!SHA:~39,1!"=="" exit /b 0
if not "!SHA:~40,1!"=="" exit /b 0
echo !SHA!| findstr /r /x "[0-9a-f]*" >nul && set SHA_OK=1
exit /b 0

:autoatualizar
:: "(goto) 2>nul" encerra o contexto do .bat (libera o arquivo) e o comando
:: seguinte ainda executa: troca este atualizador pelo novo. Sem saida na tela.
(goto) 2>nul & move /y "atualizador_novo.bat" "%~f0" >nul
