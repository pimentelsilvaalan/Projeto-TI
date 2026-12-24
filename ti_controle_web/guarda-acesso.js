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

  function paginaAtual() {
    var parte = (window.location.pathname || "").split("/").filter(Boolean).pop() || "index.html";
    if (parte.indexOf(".") === -1) parte = parte + ".html";
    return parte.toLowerCase();
  }

  var arquivo = paginaAtual();
  if (arquivo === "login.html") return;

  // Evita piscar tela proibida antes de validar o perfil
  if (document.documentElement) {
    document.documentElement.style.visibility = "hidden";
  }

  var sessao = lerSessao();
  if (!sessao || !sessao.role) {
    window.location.replace(PAGINA_LOGIN);
    return;
  }

  var permitidos = PERMISSOES_PAGINA[arquivo];
  if (permitidos && permitidos.indexOf(sessao.role) === -1) {
    window.location.replace(ROTAS_PADRAO[sessao.role] || PAGINA_LOGIN);
    return;
  }

  function revelarPagina() {
    if (document.documentElement) {
      document.documentElement.style.visibility = "";
    }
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

    var badge = document.createElement("span");
    badge.textContent = (sessao.usuario || sessao.nome || "Usuário") + " • " + sessao.role;
    badge.style.cssText = "background:rgba(255,255,255,.14);padding:4px 9px;border-radius:999px;font-weight:bold;margin-right:4px;";
    esquerda.appendChild(badge);

    links.forEach(function (item) {
      if (item.roles.indexOf(sessao.role) === -1) return;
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

    var btnSair = document.createElement("button");
    btnSair.type = "button";
    btnSair.textContent = "Sair";
    btnSair.style.cssText = "border:0;border-radius:6px;padding:5px 11px;background:#dc2626;color:#fff;font-weight:bold;cursor:pointer;";
    btnSair.addEventListener("click", function () {
      try { sessionStorage.removeItem(SESSAO_KEY); } catch (e) {}
      window.location.replace(PAGINA_LOGIN);
    });

    bar.appendChild(esquerda);
    bar.appendChild(btnSair);
    document.body.insertBefore(bar, document.body.firstChild);
  }

  window.addEventListener("DOMContentLoaded", function () {
    montarBarraDevOuSessao();
    revelarPagina();

    if (sessao.role === "desenvolvimento") return;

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
      if (mapaLinks[href] && mapaLinks[href].indexOf(sessao.role) === -1) {
        a.style.display = "none";
      }
    });
  });

  // Fallback caso DOMContentLoaded já tenha disparado
  if (document.readyState === "interactive" || document.readyState === "complete") {
    montarBarraDevOuSessao();
    revelarPagina();
  }
})();
