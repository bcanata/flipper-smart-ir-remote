// Sayfa dili: ?lang= > kayitli secim > tarayici dili. Turkce disindaki her dil Ingilizce gosterir.
(function () {
  var root = document.documentElement;
  var q = new URLSearchParams(location.search).get("lang");
  var saved = null;
  try { saved = localStorage.getItem("lang"); } catch (e) {}
  var nav = (navigator.language || "en").toLowerCase().indexOf("tr") === 0 ? "tr" : "en";
  function set(l) {
    root.setAttribute("data-lang", l);
    root.setAttribute("lang", l);
    var t = root.getAttribute("data-title-" + l);
    if (t) document.title = t;
  }
  set(q === "tr" || q === "en" ? q : saved || nav);
  document.addEventListener("click", function (e) {
    var b = e.target.closest("[data-set]");
    if (!b) return;
    var l = b.getAttribute("data-set");
    try { localStorage.setItem("lang", l); } catch (e2) {}
    set(l);
  });
})();
