(function () {
  var CHAMADOS_KEY = "ti_controle_chamados_v4";
  var TEC_KEY = "ti_controle_tecnicos_v4";
  var SESSAO_KEY = "ti_sessao_v4";
  var ATIVOS = ["aberto", "despachado", "em_atendimento", "aceito", "reaberto"];

  function lerJSON(storage, chave, fallback) {
    try { return JSON.parse(storage.getItem(chave) || JSON.stringify(fallback)); }
    catch (e) { return fallback; }
  }
  function norm(v) { return String(v || "").trim().toLowerCase(); }

  function hidratarVolante() {
    var sel = document.getElementById("atalhoTecnico");
    if (!sel) return;

    var sessao = lerJSON(sessionStorage, SESSAO_KEY, null);
    var tecs = lerJSON(localStorage, TEC_KEY, []);
    var chamados = lerJSON(localStorage, CHAMADOS_KEY, []);
    if (!Array.isArray(tecs)) tecs = [];
    if (!Array.isArray(chamados)) chamados = [];

    var mapa = {};
    var lista = tecs.filter(function (t) {
      if (!t || !t.nome) return false;
      mapa[norm(t.nome)] = true;
      return true;
    });

    chamados.forEach(function (c) {
      if (c && c.volanteNome && !mapa[norm(c.volanteNome)]) {
        mapa[norm(c.volanteNome)] = true;
        lista.push({ id: c.volanteId || ("ch_" + c.volanteNome), nome: c.volanteNome, presenca: c.status || "online" });
      }
    });

    if (sessao && sessao.role === "volante") {
      var nomeSessao = sessao.nome || sessao.usuario;
      if (nomeSessao && !mapa[norm(nomeSessao)]) {
        lista.unshift({ id: sessao.id || "sessao_vol", nome: nomeSessao, presenca: "online" });
      }
    }

    if (sel.options.length <= 1 && lista.length) {
      var frag = document.createDocumentFragment();
      var opt0 = document.createElement("option");
      opt0.value = "";
      opt0.textContent = "Selecione um técnico cadastrado";
      frag.appendChild(opt0);

      lista.forEach(function (t) {
        var opt = document.createElement("option");
        opt.value = String(t.id);
        opt.textContent = String(t.nome);
        frag.appendChild(opt);
      });
      sel.innerHTML = "";
      sel.appendChild(frag);
    }

    var nomeInput = document.getElementById("nomeTecnico");
    if (sessao && sessao.role === "volante" && !sel.value) {
      var alvo = lista.find(function (t) {
        return norm(t.nome) === norm(sessao.nome) || norm(t.nome) === norm(sessao.usuario);
      });
      if (alvo) {
        sel.value = String(alvo.id);
        if (nomeInput && !nomeInput.value) nomeInput.value = alvo.nome;
        sel.dispatchEvent(new Event("change", { bubbles: true }));
      }
    }

    var chAtivo = chamados.find(function (c) {
      return c && ATIVOS.indexOf(c.status) !== -1 &&
        sessao && norm(c.volanteNome) === norm(sessao.nome || sessao.usuario);
    });
    if (chAtivo) {
      var num = document.getElementById("numeroChamado");
      var loja = document.getElementById("lojaDestino");
      if (num && !num.value && chAtivo.ticket) num.value = chAtivo.ticket;
      if (loja && !loja.value && chAtivo.lojaNome) loja.value = chAtivo.lojaNome;
    }
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", function () { setTimeout(hidratarVolante, 60); });
  } else {
    setTimeout(hidratarVolante, 60);
  }
  window.addEventListener("pageshow", function () { setTimeout(hidratarVolante, 60); });
})();
