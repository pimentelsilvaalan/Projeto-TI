

// TI CONTROLE - NAVEGAÇÃO PRINCIPAL

function toggleMenu() {
    const sidebar = document.getElementById("sidebar");

    if (sidebar) {
        sidebar.classList.toggle("open");
    }
}

// Destinos dos módulos
const paginas = {
    "Visão geral": "../index.html",
    "Lojas": "lojas.html",
    "Inventário": "inventario.html",
    "Ocorrências e chamados": "ocorrencias.html",
    "Estoque e suprimentos": "estoque.html",
    "Retirada de toners vazios": "toners.html",
    "Visitas e atendimentos": "visitas.html",
    "Relatórios": "relatorios.html",
    "Configurações": "configuracoes.html"
};

// Abre o módulo selecionado
function showPage(nome) {
    const destino = paginas[nome];

    if (!destino) {
        console.error("Página não encontrada:", nome);
        return;
    }

    if (nome === "Visão geral") {
        window.location.href = destino;
    } else {
        window.location.href = "pages/" + destino;
    }
}
