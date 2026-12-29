// === REGRA DE ELEGIBILIDADE DE LOJA POR VOLANTE (chamados.html) ===
function normalizarLojaCh(s){
  return String(s || "").trim().toLowerCase().replace(/\s+/g, " ");
}
function obterLojasDoTecnicoCh(tec, lojas){
  if (!tec) return { ids: [], nomes: [] };
  var ids = [], nomes = [];
  function addId(v){ if (v !== undefined && v !== null && String(v).trim() !== "") ids.push(String(v).trim()); }
  function addNome(v){ var n = normalizarLojaCh(v); if (n) nomes.push(n); }
  if (Array.isArray(tec.lojasIds)) tec.lojasIds.forEach(addId);
  if (Array.isArray(tec.lojaIds)) tec.lojaIds.forEach(addId);
  if (Array.isArray(tec.lojas)) {
    tec.lojas.forEach(function(item){
      if (typeof item === "string" || typeof item === "number") { addId(item); addNome(item); }
      else if (item && typeof item === "object") { addId(item.id || item.lojaId); addNome(item.nome || item.lojaNome); }
    });
  }
  addId(tec.lojaId); addNome(tec.lojaNome || tec.loja);
  if (Array.isArray(tec.basesIds)) {
    tec.basesIds.forEach(function(bId){ (lojas || []).forEach(function(l){ if (String(l.baseId) === String(bId)) addId(l.id); }); });
  }
  if (tec.baseId) {
    (lojas || []).forEach(function(l){ if (String(l.baseId) === String(tec.baseId)) addId(l.id); });
  }
  (lojas || []).forEach(function(l){
    var lid = String(l.id || ""), lname = normalizarLojaCh(l.nome);
    if (ids.indexOf(lid) !== -1 && lname) nomes.push(lname);
    if (nomes.indexOf(lname) !== -1 && lid) ids.push(lid);
  });
  return { ids: ids, nomes: nomes };
}
function tecnicoPodeAtenderChamadoCh(tec, chamado, lojas){
  if (!tec || !chamado) return false;
  var eleg = obterLojasDoTecnicoCh(tec, lojas);
  if (!eleg.ids.length && !eleg.nomes.length) return false;
  var cLojaId = String(chamado.lojaId || "").trim();
  var lojaObj = (lojas || []).find(function(l){ return String(l.id) === cLojaId; });
  var cLojaNome = normalizarLojaCh((lojaObj && lojaObj.nome) || chamado.lojaNome || chamado.loja || "");
  if (cLojaId && eleg.ids.indexOf(cLojaId) !== -1) return true;
  if (cLojaNome && eleg.nomes.some(function(n){ return n === cLojaNome || n.indexOf(cLojaNome) !== -1 || cLojaNome.indexOf(n) !== -1; })) return true;
  return false;
}
// Ao montar o <select> de volantes de cada chamado:
// filtra tecs usando tecnicoPodeAtenderChamadoCh(t, chamado, lojas)
// e ao salvar/atribuir, valida novamente e exibe aviso bloqueando atribuição indevida.
