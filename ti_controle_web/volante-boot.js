(function () {
  var CHAMADOS_KEY = "ti_controle_chamados_v4";
  var TEC_KEY = "ti_controle_tecnicos_v4";
  var SESSAO_KEY = "ti_sessao_v4";
  var ATIVOS = ["aberto", "despachado", "em_atendimento", "aceito", "reaberto"];

  function lerJSON(storage, chave, fallback) {
    try {
      var raw = JSON.parse(storage.getItem(chave) || JSON.stringify(fallback));
      return raw === null || raw === undefined ? fallback : raw;
    } catch (e) {
      return fallback;
    }
  }

  function norm(v) {
    return String(v || "").trim().toLowerCase();
  }

  function hidratarVolante() {
    var sel = document.getElementById("atalhoTecnico");
    if (!sel) return;

    var sessao = lerJSON(sessionStorage, SESSAO_KEY, null);
    var tecs = lerJSON(localStorage, TEC_KEY, []);
    var chamados = lerJSON(localStorage, CHAMADOS_KEY, []);
    if (!Array.isArray(tecs)) tecs = [];
    if (!Array.isArray(chamados)) chamados = [];

    var mapa = {};
    var lista = [];

    tecs.forEach(function (t) {
      if (!t || !t.nome) return;
      var k = norm(t.nome);
      if (mapa[k]) return;
      mapa[k] = true;
      lista.push({ id: t.id || ("tec_" + k), nome: t.nome, presenca: t.presenca || "online" });
    });

    chamados.forEach(function (c) {
      if (!c || !c.volanteNome) return;
      var k = norm(c.volanteNome);
      if (mapa[k]) return;
      mapa[k] = true;
      lista.push({
        id: c.volanteId || ("ch_" + k.replace(/[^a-z0-9]/g, "_")),
        nome: c.volanteNome,
        presenca: c.status || "online"
      });
    });

    if (sessao && sessao.role === "volante") {
      var nomeSessao = String(sessao.nome || sessao.usuario || "").trim();
      var ks = norm(nomeSessao);
      if (nomeSessao && !mapa[ks]) {
        mapa[ks] = true;
        lista.unshift({
          id: sessao.tecnicoId || sessao.id || ("sessao_" + ks.replace(/[^a-z0-9]/g, "_")),
          nome: nomeSessao,
          presenca: "online"
        });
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
      if (!c || ATIVOS.indexOf(c.status) === -1) return false;
      if (!sessao || sessao.role !== "volante") return false;
      return norm(c.volanteNome) === norm(sessao.nome) || norm(c.volanteNome) === norm(sessao.usuario);
    });

    if (chAtivo) {
      var num = document.getElementById("numeroChamado");
      var base = document.getElementById("baseOrigem");
      var loja = document.getElementById("lojaDestino");
      if (num && !num.value && chAtivo.ticket) num.value = chAtivo.ticket;
      if (base && !base.value && chAtivo.baseNome) base.value = chAtivo.baseNome;
      if (loja && !loja.value && chAtivo.lojaNome) loja.value = chAtivo.lojaNome;
    }
  }

  function agendar() {
    setTimeout(hidratarVolante, 40);
    setTimeout(hidratarVolante, 250);
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", agendar);
  } else {
    agendar();
  }
  window.addEventListener("load", agendar);
  window.addEventListener("pageshow", agendar);
})();
