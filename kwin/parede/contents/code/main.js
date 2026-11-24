// Parede de vídeos: as janelas mpv abertas pelo ~/.local/bin/parede (app-id "mpv-parede") se distribuem
// numa grade no monitor vertical e valem em todas as áreas de trabalho, então ficam lá enquanto o
// principal está em outra coisa. O som segue o foco: ao ativar uma janela, a unit parede-som@<n> manda
// os mpv trocarem o mudo. Independente do monitor-layouts (que usa uma área de trabalho por modo).

// o monitor da parede é o que está em retrato (mais alto que largo); sem nenhum, o segundo monitor
function telaVertical() {
    const telas = workspace.screens;
    return telas.find(s => s.geometry.height > s.geometry.width)
        || (telas.length > 1 ? telas[telas.length - 1] : telas[0]);
}
const CLASSE = "mpv-parede";
const GAP = 6;
const ATE_UMA_COLUNA = 4;  // até 4 vídeos 16:9 empilham nos 1080 px do vertical; mais que isso, 2 colunas

const daParede = w => w.resourceClass === CLASSE;

// retângulo de cada janela da parede (na ordem do número); `fora` é a janela que está saindo: no
// windowRemoved ela ainda está na lista
function celulas(fora) {
    const tela = telaVertical();
    const ws = workspace.windowList().filter(w => daParede(w) && w !== fora)
        .sort((a, b) => a.caption.localeCompare(b.caption, undefined, {numeric: true}));
    if (!tela || !ws.length)
        return [];
    const a = workspace.clientArea(KWin.MaximizeArea, tela, workspace.currentDesktop);
    const colunas = ws.length > ATE_UMA_COLUNA ? 2 : 1;
    const linhas = Math.ceil(ws.length / colunas);
    const largura = Math.floor((a.width - 2 * GAP) / colunas) - GAP;
    const altura = Math.floor(largura * 9 / 16);  // o mpv trava em 16:9: a célula é do tamanho do vídeo
    const bloco = linhas * altura + (linhas - 1) * GAP;
    const y0 = a.y + Math.max(GAP, Math.floor((a.height - bloco) / 2));  // o bloco fica centrado na altura
    return ws.map((w, i) => ({w, rect: {
        x: a.x + GAP + (i % colunas) * (largura + GAP), y: y0 + Math.floor(i / colunas) * (altura + GAP),
        width: largura, height: altura,
    }}));
}

const fora = (f, r) => Math.abs(f.x - r.x) > 2 || Math.abs(f.y - r.y) > 2
    || Math.abs(f.width - r.width) > 2 || Math.abs(f.height - r.height) > 2;

function grade(saindo) {
    for (const {w, rect} of celulas(saindo)) {
        w.desktops = [];
        w.minimized = false;
        w.fullScreen = false;
        if (fora(w.frameGeometry, rect))
            w.frameGeometry = rect;
    }
}

// Quem mexe numa janela da parede (o mpv restaurando o tamanho, o tiling reorganizando ao fechar outra)
// é desfeito: a janela fora da célula volta para ela. Limite de correções por segundo para não brigar
// para sempre com quem insistir.
const LIMITE = 12;
let correcoes = [];
function guardar(w) {
    w.frameGeometryChanged.connect(() => {
        const agora = Date.now();
        correcoes = correcoes.filter(t => agora - t < 1000);
        const c = celulas().find(c => c.w === w);
        if (c && fora(w.frameGeometry, c.rect) && correcoes.length < LIMITE) {
            correcoes.push(agora);
            grade();
        }
    });
}

workspace.windowAdded.connect(w => {
    if (daParede(w)) {
        guardar(w);
        grade();
    }
});
workspace.windowRemoved.connect(w => { if (daParede(w)) grade(w); });
workspace.windowActivated.connect(w => {
    const n = w && daParede(w) && /^parede-(\d+)/.exec(w.caption);
    if (n)
        callDBus("org.freedesktop.systemd1", "/org/freedesktop/systemd1", "org.freedesktop.systemd1.Manager",
                 "StartUnit", `parede-som@${n[1]}.service`, "replace");
});

// Avisa o ~/.local/bin/parede-vigia de quais janelas do Zen estão visíveis (não minimizadas e na área
// atual): o vigia só entrega o vídeo à parede quando nenhuma delas mostra o título que está tocando.
const ehZen = w => /^zen/i.test(w.resourceClass);

function avisarVigia() {
    const janelas = workspace.windowList().filter(ehZen).map(w => ({
        c: w.caption,
        v: !w.minimized && (w.desktops.length === 0 || w.desktops.some(d => d.id === workspace.currentDesktop.id)),
    }));
    callDBus("org.parede.Vigia", "/org/parede/Vigia", "org.parede.Vigia", "Zen", JSON.stringify(janelas));
}

function observarZen(w) {
    if (!ehZen(w))
        return;
    w.captionChanged.connect(avisarVigia);
    w.minimizedChanged.connect(avisarVigia);
    w.desktopsChanged.connect(avisarVigia);
}

workspace.windowList().forEach(observarZen);
workspace.windowAdded.connect(w => { observarZen(w); if (ehZen(w)) avisarVigia(); });
workspace.windowRemoved.connect(w => { if (ehZen(w)) avisarVigia(); });
workspace.currentDesktopChanged.connect(avisarVigia);
workspace.windowActivated.connect(avisarVigia);
avisarVigia();

// O visualizador de réplicas (~/.local/share/parede/replicas.qml) ocupa o vertical inteiro, em tela cheia.
workspace.windowAdded.connect(w => {
    if (w.caption !== "parede-replicas")
        return;
    const tela = telaVertical();
    if (tela)
        workspace.sendClientToScreen(w, tela);
    w.desktops = [];
    w.fullScreen = true;
    if (tela)
        w.frameGeometry = tela.geometry;  // o monitor inteiro, sem reservar a faixa do painel
});
