(function () {
  var SESSAO_KEY = "ti_sessao_v4";
  var PAGINA_LOGIN = "./login.html";
  var ROTAS_PADRAO = {
    volante: "./index.html",
    tecnico: "./chamados.html",
    administrativo: "./chamados.html",
    desenvolvimento: "./chamados.html"
  };
  var PERMISSOES_PAGINA = {
    "index.html": ["volante", "desenvolvimento"],
    "chamados.html": ["tecnico", "administrativo", "desenvolvimento"],
    "abrir-chamado.html": ["tecnico", "administrativo", "desenvolvimento"],
    "historico.html": ["volante", "tecnico", "administrativo", "desenvolvimento"],
    "cadastros.html": ["administrativo", "desenvolvimento"]
  };

  function lerSessao() {
    try { return JSON.parse(sessionStorage.getItem(SESSAO_KEY) || "null"); }
    catch (e) { return null; }
  }

  function gravarSessao(sessao) {
    try { sessionStorage.setItem(SESSAO_KEY, JSON.stringify(sessao)); }
    catch (e) {}
  }

  function paginaAtual() {
    var parte = (window.location.pathname || "").split("/").filter(Boolean).pop() || "index.html";
    if (parte.indexOf(".") === -1) parte = parte + ".html";
    return parte.toLowerCase();
  }

  var arquivo = paginaAtual();
  if (arquivo === "login.html") return;

  if (document.documentElement) {
    document.documentElement.style.visibility = "hidden";
  }

  var sessao = lerSessao();
  if (!sessao || !sessao.role) {
    window.location.replace(PAGINA_LOGIN);
    return;
  }

  var isDev = sessao.role === "desenvolvimento";
  var subperfilValidos = ["full", "volante", "tecnico", "administrativo"];
  var viewAs = isDev && subperfilValidos.indexOf(sessao.viewAs) !== -1 ? sessao.viewAs : "full";
  var perfilEfetivo = isDev && viewAs !== "full" ? viewAs : sessao.role;

  var permitidos = PERMISSOES_PAGINA[arquivo];
  if (permitidos && permitidos.indexOf(perfilEfetivo) === -1) {
    window.location.replace(ROTAS_PADRAO[perfilEfetivo] || PAGINA_LOGIN);
    return;
  }

  function revelarPagina() {
    if (document.documentElement) {
      document.documentElement.style.visibility = "";
    }
  }

  function removerBotoesTrocarPerfilAntigos() {
    var candidatos = document.querySelectorAll("header button, header a, nav button, nav a, button, a");
    Array.prototype.forEach.call(candidatos, function (el) {
      if (el.closest && el.closest("#ti-guarda-bar")) return;
      var texto = (el.textContent || "").trim().toLowerCase().replace(/\s+/g, " ");
      var id = (el.id || "").toLowerCase();
      var dataAcao = (el.getAttribute("data-acao") || el.getAttribute("data-action") || "").toLowerCase();
      var onclick = (el.getAttribute("onclick") || "").toLowerCase();
      var ehTrocarPerfil =
        texto === "trocar perfil" ||
        texto === "qa / perfis" ||
        id.indexOf("trocarperfil") !== -1 ||
        id.indexOf("trocar-perfil") !== -1 ||
        dataAcao.indexOf("trocar") !== -1 ||
        onclick.indexOf("login.html") !== -1 && texto.indexOf("perfil") !== -1;

      if (ehTrocarPerfil) {
        el.remove();
      }
    });
  }

  function montarBarraDevOuSessao() {
    if (document.getElementById("ti-guarda-bar")) return;

    var links = [
      { href: "./index.html", label: "Volante", roles: ["volante", "desenvolvimento"] },
      { href: "./chamados.html", label: "Chamados", roles: ["tecnico", "administrativo", "desenvolvimento"] },
      { href: "./abrir-chamado.html", label: "Abrir chamado", roles: ["tecnico", "administrativo", "desenvolvimento"] },
      { href: "./cadastros.html", label: "Cadastros", roles: ["administrativo", "desenvolvimento"] },
      { href: "./historico.html", label: "Histórico", roles: ["volante", "tecnico", "administrativo", "desenvolvimento"] }
    ];

    var bar = document.createElement("div");
    bar.id = "ti-guarda-bar";
    bar.style.cssText = [
      "position:sticky;top:0;z-index:9999;",
      "display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:8px;",
      "background:#0b2540;color:#fff;padding:8px 14px;font-family:Arial,sans-serif;font-size:12.5px;",
      "box-shadow:0 2px 8px rgba(0,0,0,.18)"
    ].join("");

    var esquerda = document.createElement("div");
    esquerda.style.cssText = "display:flex;flex-wrap:wrap;align-items:center;gap:6px;";

    var rotuloSessao = isDev ? "desenvolvimento/" + viewAs : sessao.role;

    var badge = document.createElement("span");
    badge.textContent = (sessao.usuario || sessao.nome || "Usuário") + " • " + rotuloSessao;
    badge.style.cssText = "background:rgba(255,255,255,.14);padding:4px 9px;border-radius:999px;font-weight:bold;margin-right:4px;";
    esquerda.appendChild(badge);

    links.forEach(function (item) {
      if (item.roles.indexOf(perfilEfetivo) === -1) return;
      var a = document.createElement("a");
      a.href = item.href;
      a.textContent = item.label;
      var ativo = arquivo === item.href.replace(/^\.\//, "").toLowerCase();
      a.style.cssText = [
        "text-decoration:none;padding:5px 10px;border-radius:6px;font-weight:bold;",
        ativo ? "background:#f59e0b;color:#111827;" : "background:#fff;color:#0b2540;"
      ].join("");
      esquerda.appendChild(a);
    });

    var direita = document.createElement("div");
    direita.style.cssText = "display:flex;flex-wrap:wrap;align-items:center;gap:6px;";

    if (isDev) {
      var selectSub = document.createElement("select");
      selectSub.setAttribute("aria-label", "Subperfil de teste");
      selectSub.style.cssText = "border:0;border-radius:6px;padding:5px 8px;font-weight:bold;background:#fef3c7;color:#111827;cursor:pointer;";
      [
        { value: "full", label: "Subperfil: desenvolvimento/full" },
        { value: "volante", label: "Subperfil: desenvolvimento/volante" },
        { value: "tecnico", label: "Subperfil: desenvolvimento/tecnico" },
        { value: "administrativo", label: "Subperfil: desenvolvimento/administrativo" }
      ].forEach(function (op) {
        var opt = document.createElement("option");
        opt.value = op.value;
        opt.textContent = op.label;
        if (op.value === viewAs) opt.selected = true;
        selectSub.appendChild(opt);
      });

      selectSub.addEventListener("change", function () {
        var escolhida = selectSub.value;
        sessao.viewAs = escolhida;
        gravarSessao(sessao);
        var destino = escolhida === "full" ? ROTAS_PADRAO.desenvolvimento : ROTAS_PADRAO[escolhida];
        window.location.replace(destino || "./chamados.html");
      });

      direita.appendChild(selectSub);
    }

    var btnSair = document.createElement("button");
    btnSair.type = "button";
    btnSair.textContent = "Sair";
    btnSair.style.cssText = "border:0;border-radius:6px;padding:5px 11px;background:#dc2626;color:#fff;font-weight:bold;cursor:pointer;";
    btnSair.addEventListener("click", function () {
      try { sessionStorage.removeItem(SESSAO_KEY); } catch (e) {}
      window.location.replace(PAGINA_LOGIN);
    });

    direita.appendChild(btnSair);

    bar.appendChild(esquerda);
    bar.appendChild(direita);
    document.body.insertBefore(bar, document.body.firstChild);
  }

  function aplicarOcultamentoLinks() {
    if (perfilEfetivo === "desenvolvimento") return;

    var mapaLinks = {
      "cadastros.html": ["administrativo", "desenvolvimento"],
      "abrir-chamado.html": ["tecnico", "administrativo", "desenvolvimento"],
      "chamados.html": ["tecnico", "administrativo", "desenvolvimento"],
      "historico.html": ["volante", "tecnico", "administrativo", "desenvolvimento"],
      "index.html": ["volante", "desenvolvimento"]
    };

    Array.prototype.forEach.call(document.querySelectorAll("a[href]"), function (a) {
      if (a.closest && a.closest("#ti-guarda-bar")) return;
      var href = (a.getAttribute("href") || "").replace(/^\.\//, "").toLowerCase();
      if (mapaLinks[href] && mapaLinks[href].indexOf(perfilEfetivo) === -1) {
        a.style.display = "none";
      }
    });
  }

  function observarBotoesTardios() {
    if (typeof MutationObserver === "undefined" || !document.body) return;
    var obs = new MutationObserver(function () {
      removerBotoesTrocarPerfilAntigos();
    });
    obs.observe(document.body, { childList: true, subtree: true });
    setTimeout(function () { obs.disconnect(); }, 4000);
  }

  function inicializar() {
    montarBarraDevOuSessao();
    removerBotoesTrocarPerfilAntigos();
    aplicarOcultamentoLinks();
    observarBotoesTardios();
    revelarPagina();
  }

  window.addEventListener("DOMContentLoaded", inicializar);

  if (document.readyState === "interactive" || document.readyState === "complete") {
    inicializar();
  }
})();
