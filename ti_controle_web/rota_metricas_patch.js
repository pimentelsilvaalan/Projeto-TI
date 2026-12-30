window.TI_ROTA_METRICAS = (function () {
  function parseDataHoraBR(s) {
    if (!s) return null;
    if (s instanceof Date) return isNaN(s.getTime()) ? null : s;
    var m = String(s).trim().match(/^(\d{2})\/(\d{2})\/(\d{4}),?\s*(\d{2}):(\d{2})(?::(\d{2}))?$/);
    if (m) {
      var d = new Date(+m[3], +m[2] - 1, +m[1], +m[4], +m[5], +(m[6] || 0));
      return isNaN(d.getTime()) ? null : d;
    }
    var d2 = new Date(s);
    return isNaN(d2.getTime()) ? null : d2;
  }

  function haversineKm(a, b) {
    var R = 6371, toRad = function (x) { return x * Math.PI / 180; };
    var dLat = toRad(b[0] - a[0]), dLng = toRad(b[1] - a[1]);
    var h = Math.sin(dLat / 2) ** 2 + Math.cos(toRad(a[0])) * Math.cos(toRad(b[0])) * Math.sin(dLng / 2) ** 2;
    return 2 * R * Math.asin(Math.sqrt(h));
  }

  function formatDuracao(ms) {
    if (!ms || ms < 0) return "-";
    var min = Math.round(ms / 60000);
    var h = Math.floor(min / 60), r = min % 60;
    return h > 0 ? (h + "h " + r + "min") : (r + " min");
  }

  function calcularMetricas(eventos, chamado) {
    var evs = (eventos || []).slice().sort(function (a, b) { return (a.numero || 0) - (b.numero || 0); });
    var inicioChamado = evs.length ? parseDataHoraBR(evs[0].dataHora) : parseDataHoraBR(chamado && chamado.aberturaEm);
    var fimChamado = evs.length ? parseDataHoraBR(evs[evs.length - 1].dataHora) : parseDataHoraBR(chamado && chamado.encerradoEm);

    function achar(padrao) {
      return evs.find(function (e) { return String(e.nome || e.tipo || "").toLowerCase().indexOf(padrao) !== -1; });
    }
    var ini1 = achar("3. in"), fim1 = achar("4. fin");
    var ini2 = achar("9. in"), fim2 = achar("10. fin");
    var msAtend = 0;
    if (ini1 && fim1) { var d1 = parseDataHoraBR(fim1.dataHora) - parseDataHoraBR(ini1.dataHora); if (d1 > 0) msAtend += d1; }
    if (ini2 && fim2) { var d2 = parseDataHoraBR(fim2.dataHora) - parseDataHoraBR(ini2.dataHora); if (d2 > 0) msAtend += d2; }

    var distLinhaRetaKm = 0;
    for (var i = 1; i < evs.length; i++) {
      if (isFinite(evs[i - 1].lat) && isFinite(evs[i].lat)) {
        distLinhaRetaKm += haversineKm([evs[i - 1].lat, evs[i - 1].lng], [evs[i].lat, evs[i].lng]);
      }
    }

    return {
      tempoTotalChamado: (inicioChamado && fimChamado) ? formatDuracao(fimChamado - inicioChamado) : "-",
      tempoAtendimento: msAtend > 0 ? formatDuracao(msAtend) : "-",
      distLinhaRetaKm: distLinhaRetaKm
    };
  }

  async function desenharRotaReal(map, layerGroup, pontos, onMetricas) {
    if (!window.L || !map || !layerGroup || !pontos || pontos.length < 2) return;
    var coordsStr = pontos.map(function (p) { return p[1] + "," + p[0]; }).join(";");
    var url = "https://router.project-osrm.org/route/v1/driving/" + coordsStr + "?overview=full&geometries=geojson";
    try {
      var res = await fetch(url);
      var data = await res.json();
      if (data && data.code === "Ok" && data.routes && data.routes[0]) {
        var r = data.routes[0];
        var latLngs = r.geometry.coordinates.map(function (c) { return [c[1], c[0]]; });
        L.polyline(latLngs, { color: "#0f766e", weight: 4 }).addTo(layerGroup);
        if (onMetricas) onMetricas({
          distanciaKm: (r.distance / 1000).toFixed(1) + " km (ruas)",
          duracaoRota: formatDuracao(r.duration * 1000),
          fonte: "OSRM"
        });
        return;
      }
    } catch (e) {}

    L.polyline(pontos, { color: "#0f766e", weight: 3.5, dashArray: "6,6" }).addTo(layerGroup);
    var dist = 0;
    for (var i = 1; i < pontos.length; i++) dist += haversineKm(pontos[i - 1], pontos[i]);
    if (onMetricas) onMetricas({ distanciaKm: dist.toFixed(1) + " km (estimado)", duracaoRota: "-", fonte: "fallback" });
  }

  return { calcularMetricas: calcularMetricas, desenharRotaReal: desenharRotaReal };
})();
