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
    var parte = (window.location.pathname || "").split("/").pop();
    return parte || "index.html";
  }

  var arquivo = paginaAtual();
  var sessao = lerSessao();

  if (arquivo === "login.html") return;

  if (!sessao || !sessao.role) {
    window.location.replace(PAGINA_LOGIN);
    return;
  }

  var permitidos = PERMISSOES_PAGINA[arquivo];
  if (permitidos && permitidos.indexOf(sessao.role) === -1) {
    window.location.replace(ROTAS_PADRAO[sessao.role] || PAGINA_LOGIN);
    return;
  }

  window.addEventListener("DOMContentLoaded", function () {
    if (sessao.role === "desenvolvimento") return;
    var mapaLinks = {
      "cadastros.html": ["administrativo", "desenvolvimento"],
      "abrir-chamado.html": ["tecnico", "administrativo", "desenvolvimento"],
      "chamados.html": ["tecnico", "administrativo", "desenvolvimento"],
      "historico.html": ["volante", "tecnico", "administrativo", "desenvolvimento"],
      "index.html": ["volante", "desenvolvimento"]
    };
    Array.prototype.forEach.call(document.querySelectorAll("a[href]"), function (a) {
      var href = (a.getAttribute("href") || "").replace(/^\.\//, "");
      if (mapaLinks[href] && mapaLinks[href].indexOf(sessao.role) === -1) {
        a.style.display = "none";
      }
    });
  });
})();
