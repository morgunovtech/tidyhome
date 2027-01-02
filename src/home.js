/* tidyhome: the home screen of ZimaOS as one grid of widgets and apps. https://github.com/morgunovtech/tidyhome */
/* This file and home.css are laid into ZimaOS's page by the "tidyhome" script. Unofficial: not made by IceWhale. */
/* To see ZimaOS's own page, open it with "?native" at the end of the address. */

/* 1. The settings of the screen. They live in the ZimaOS profile of whoever is signed in (a key of our own, written through ZimaOS's own API), so they are the same on every device. */
/* A copy in this browser only spares a flash on opening. Whatever comes from the profile is checked and never becomes HTML. */
var GS = (function () {
  var NATIVE = /[?&]native\b/.test(location.search),
    URL = "/v1/users/current/custom/tidyhome",
    KEEP = "gs-screen",
    IDS = ["clock", "cpu", "ram", "own", "disks", "ups", "backup", "now", "net", "tidy"],
    JOIN = ["ram", "own", "disks", "backup", "net"],
    PHONE = matchMedia("(max-width:640px)");
  var root = document.documentElement,
    sheet = null,
    told = [],
    done = 0,
    line = Promise.resolve(),
    held = null,
    waiting = [],
    /* The ticks saved a moment ago. */
    fresh = [],
    later;
  function place(p) {
    var lat = p && Number(p.lat),
      lon = p && Number(p.lon);
    return p &&
      p.lat !== null &&
      p.lon !== null &&
      Number.isFinite(lat) &&
      Number.isFinite(lon) &&
      Math.abs(lat) <= 90 &&
      Math.abs(lon) <= 180
      ? {
          lat: Math.round(lat * 100) / 100,
          lon: Math.round(lon * 100) / 100,
          name: String(p.name || "").slice(0, 60),
        }
      : null;
  }
  function list(a) {
    return (Array.isArray(a) ? a : [])
      .filter(function (x, i, all) {
        return typeof x === "string" && x && x.length < 200 && all.indexOf(x) === i;
      })
      .slice(0, 200);
  }
  /* Before which app a block stands: after how many of them, by its first widget. */
  function slots(a) {
    var out = {};
    IDS.forEach(function (x) {
      var n = a && typeof a === "object" ? Number(a[x]) : 0;
      if (n > 0 && n < 1000) {
        out[x] = Math.floor(n);
      }
    });
    return out;
  }
  /* Seconds by a name. */
  function times(a) {
    var out = {};
    Object.keys(a && typeof a === "object" ? a : {})
      .slice(0, 200)
      .forEach(function (x) {
        if (x.length < 200 && Number(a[x]) > 0) {
          out[x] = Math.floor(Number(a[x]));
        }
      });
    return out;
  }
  function clean(s) {
    var order = list(s.order).filter(function (x) {
      return IDS.indexOf(x) >= 0;
    });
    IDS.forEach(function (x) {
      if (order.indexOf(x) < 0) {
        order.push(x);
      }
    });
    var out = {
      v: 1,
      names: s.names !== false,
      size: ["s", "m", "l"].indexOf(s.size) >= 0 ? s.size : "m",
      hide: list(s.hide),
      order: order,
      join: (Array.isArray(s.join) ? list(s.join) : JOIN).filter(function (x) {
        return x !== "clock" && IDS.indexOf(x) >= 0;
      }),
      off: list(s.off).filter(function (x) {
        return IDS.indexOf(x) >= 0;
      }),
      at: slots(s.at),
      place: place(s.place),
      /* Your own key for the stations of IQAir; without one the air is counted by a model. */
      air: typeof s.air === "string" && /^[\w-]{8,80}$/.test(s.air) ? s.air : "",
      /* The first word about the clean-up at night was shown. */
      told: s.told === true,
      /* The same of the word that apps update themselves. */
      toldUpdates: s.toldUpdates === true,
      /* The apps that are not to be updated, by their folders. The night service (src/tidy, "read_skips") reads this list in the profile of every user. */
      skip: list(s.skip),
      /* When you took an app off that list, by the clock of the server: until a night has read it, the figures still say that the app is left out. */
      unskipped: times(s.unskipped),
    };
    /* What a later version has put there stays as it is, or a way back would lose it: all of it together up to 8000 letters. */
    var room = 8000;
    Object.keys(s).forEach(function (x) {
      if (!own(out, x) && x !== "__proto__") {
        var n = x.length + (JSON.stringify(s[x]) || "").length;
        if (n <= room) {
          room -= n;
          out[x] = s[x];
        }
      }
    });
    return out;
  }
  function own(o, key) {
    return !!o && Object.prototype.hasOwnProperty.call(o, key);
  }
  function first() {
    return clean({});
  }
  function kept() {
    try {
      var s = JSON.parse(localStorage.getItem(KEEP));
      return s && s.v === 1 ? clean(s) : null;
    } catch (e) {
      return null;
    }
  }
  /* Nobody has moved a widget yet, or the layout was reset. */
  function usual(p) {
    var s = p || Z.now;
    return s.order.join() === IDS.join() && s.join.join() === JOIN.join() && !Object.keys(s.at).length;
  }
  /* The widgets by blocks: a joined one stands in the block of the one before it. The clock is ZimaOS's own card and always stands alone. */
  /* On a phone the usual layout begins with the answer about a restart, a card of its own; a layout that you made is the same everywhere. */
  function blocks() {
    var all = [],
      cur = null,
      s = Z.now,
      first = PHONE.matches && usual() ? ["clock", "now"] : [],
      order = first.concat(
        s.order.filter(function (x) {
          return first.indexOf(x) < 0;
        }),
      );
    order.forEach(function (id) {
      var joined = s.join.indexOf(id) >= 0 && !(first.length && id === "net");
      if (cur && cur.ids[0] !== "clock" && id !== "clock" && joined) {
        cur.ids.push(id);
      } else {
        all.push((cur = { ids: [id], at: s.at[id] || 0 }));
      }
    });
    all.sort(function (a, b) {
      return a.at - b.at;
    });
    /* The apps have 1000, 2000, 3000 and so on in the grid (home.css knows them by their place). */
    all.forEach(function (b, i) {
      b.order = b.at * 1000 + i + (b.at ? 1 : -100);
    });
    return all;
  }
  /* Saves the blocks as they are given; "more", a function, is saved in the same go. */
  function arrange(all, more) {
    var made = { order: [], join: [], at: {} };
    all.forEach(function (b) {
      made.order = made.order.concat(b.ids);
      made.join = made.join.concat(b.ids.slice(1));
      made.at[b.ids[0]] = b.at;
    });
    return Z.save(function (s) {
      return Object.assign({}, made, more && more(s));
    });
  }
  function rule(key) {
    return key.indexOf("link:") === 0
      ? '[data-app-key]:has(img[alt="' + CSS.escape(key.slice(5)) + '"])'
      : '[data-app-key="' + CSS.escape("zimaapp://" + key) + '"]';
  }
  function apply() {
    var s = Z.now;
    if (!sheet) {
      sheet = document.createElement("style");
      document.head.append(sheet);
      sheet.disabled = !Z.on;
    }
    var apps = "";
    for (var n = 1; n < 100; n++) {
      apps += ".gs-grid .grid>.apps-panel-app-card-item:nth-child(" + n + "){order:" + n * 1000 + "}";
    }
    sheet.textContent =
      apps +
      s.hide
        .map(function (k) {
          return rule(k) + "{display:none!important}";
        })
        .join("\n");
    root.classList.toggle("gs-noname", !s.names);
    root.classList.toggle("gs-noclock", s.off.indexOf("clock") >= 0);
    root.dataset.gsSize = s.size;
    blocks().forEach(function (b) {
      if (b.ids[0] === "clock") {
        root.style.setProperty("--gs-clock", String(b.order));
      }
    });
    told.forEach(function (f) {
      f();
    });
  }
  function call(body, what) {
    var t = localStorage.getItem("access_token");
    if (!t) {
      return Promise.reject(new Error("signed out"));
    }
    return fetch(URL + (what || ""), {
      method: body ? "POST" : "GET",
      cache: "no-store",
      headers: { Authorization: t, "Content-Type": "application/json" },
      body: body,
      signal: AbortSignal.timeout(10000),
    })
      .then(function (r) {
        return r.ok ? r.json() : Promise.reject(new Error(String(r.status)));
      })
      .then(function (r) {
        return r.success === 200 ? r.data : Promise.reject(new Error(String(r.message)));
      });
  }
  /* As it lies in the profile: what nobody has set is not there. */
  function raw() {
    return call().then(function (s) {
      return s && s.v === 1 ? s : { v: 1 };
    });
  }
  /* One change laid over what the profile holds. */
  function lay(s, change) {
    return Object.assign({}, s, typeof change === "function" ? change(clean(s)) : change);
  }
  /* What the profile holds, with the changes that are still on their way. */
  function show() {
    Z.now = clean(waiting.reduce(lay, held));
    try {
      /* Without the key for IQAir: that one stays in the profile, and does not lie in a browser that others use too. */
      localStorage.setItem(KEEP, JSON.stringify(Object.assign({}, Z.now, { air: "" })));
    } catch (e) {}
    apply();
  }
  /* Puts entries on a list or takes them off; what another window put there stays. */
  function flip(key, ids, on) {
    return function (s) {
      var out = {},
        without = function (all, some) {
          return all.filter(function (x) {
            return some.indexOf(x) < 0;
          });
        };
      out[key] = on ? s[key].concat(without(ids, s[key])) : without(s[key], ids);
      return out;
    };
  }
  /* ZimaOS keeps the profile as it was sent last, whole, and offers no way to write only if nobody else has: of two windows that save at the same moment the later one wipes out the other's tick, and that app would be updated. So a moment later it is looked whether the ticks of this window are there, and what is gone is laid over the rest once more. */
  /* Only within that moment, asked again right before it is written: a page that was asleep would put an old tick over a newer one. And only for who is still signed in. */
  function young(x) {
    var age = Date.now() - x.at;
    return age >= 0 && age < 5000 && x.who === localStorage.getItem("access_token");
  }
  function look() {
    var n = done;
    raw()
      .then(function (s) {
        if (n !== done || waiting.length) {
          lookSoon();
          return;
        }
        var mine = fresh;
        fresh = [];
        function again(s) {
          var want = {},
            seen = {};
          /* On an empty profile a change says by itself which app it ticks or takes off; of several the last one counts. */
          mine.filter(young).forEach(function (x) {
            var mark = clean(lay({}, x.change));
            Object.keys(x.back).forEach(function (id) {
              seen[id] = Math.max(own(seen, id) ? seen[id] : 0, x.back[id]);
            });
            Object.keys(mark.unskipped).forEach(function (id) {
              delete want[id];
            });
            mark.skip.forEach(function (id) {
              want[id] = own(seen, id) ? seen[id] : 0;
            });
          });
          /* Only what leaves an app alone is laid again, so the worst it can lay is to leave an app alone: a lost "update it" waits until somebody ticks again. It writes the whole profile like any save, and can still cross with another one. */
          /* Who takes a tick off notes when. A note newer than any this window had seen when it ticked means that somebody did so since, and then it stays off; a profile that was only written over has none, or an old one. So no clock of a device is asked. */
          var gone = Object.keys(want).filter(function (id) {
            return s.skip.indexOf(id) < 0 && !(s.unskipped[id] > want[id]);
          });
          gone.forEach(function (id) {
            delete s.unskipped[id];
          });
          return { skip: s.skip.concat(gone), unskipped: s.unskipped };
        }
        if (JSON.stringify(clean(lay(s, again))) !== JSON.stringify(clean(s))) {
          return Z.save(again, true, true);
        }
        /* Nothing to write, and what was read is drawn: a lost "update it" would stand there as saved. */
        held = clean(s);
        show();
      })
      .catch(function () {
        /* Not kept for later: by then another window may have changed its mind. */
        fresh = [];
      });
  }
  function lookSoon() {
    clearTimeout(later);
    later = setTimeout(look, 2000);
  }
  var Z = {
    now: kept() || first(),
    native: NATIVE,
    own: own,
    /* False: the page is ZimaOS's own, because the figures do not come. */
    on: true,
    show: function (on) {
      if (Z.on === on) {
        return;
      }
      Z.on = on;
      [document.getElementById("tidyhome"), sheet].forEach(function (s) {
        if (s) {
          s.disabled = !on;
        }
      });
    },
    /* What this server has no figures for: such a widget is not offered anywhere. */
    absent: ["ups", "backup", "tidy"],
    names: {
      clock: "Clock and weather",
      cpu: "CPU",
      ram: "RAM",
      own: "Built-in storage",
      disks: "Disks",
      ups: "UPS",
      now: "Restart, safe to unplug",
      net: "Network",
      backup: "Backup",
      tidy: "Tidy",
    },
    /* What the night service told last, as it stands in the figures; undefined: an older one, or no figures yet; null: no news of a night. */
    tidy: undefined,
    /* A name as an app gives it: in one line, without the marks that would turn the text around it. */
    title: function (text) {
      return String(text)
        .replace(/[\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, "")
        .replace(/\s+/g, " ")
        .trim();
    },
    /* The figures of the server lie in the same profile, so ZimaOS gives them only to who is signed in. */
    figures: function () {
      return call(null, "-now");
    },
    known: false,
    rule: rule,
    blocks: blocks,
    usual: usual,
    phone: PHONE,
    arrange: arrange,
    flip: flip,
    listen: function (f) {
      told.push(f);
    },
    /* It is read after the changes on their way have been saved; an answer that a new change has overtaken is dropped. */
    load: function () {
      return line
        .catch(function () {})
        .then(function () {
          var n = done;
          return raw().then(function (s) {
            Z.known = true;
            /* An answer from before the last change is dropped. */
            if (n === done) {
              held = clean(s);
              show();
            }
          });
        });
    },
    /* Seen at once, saved one after another. Each change is laid over what the profile holds at that moment: another device may have changed the rest. What was not saved goes back, and is not sent later. */
    /* A change that is a function gets what the profile holds and says what to change: so a list grows by one app, and is not written over with the one that this window knows. "bare": only the change is added, so that the usual layout is not written down for a person who has set nothing and never gets a later one. "once": it is not looked after any more. */
    save: function (change, bare, once) {
      waiting.push(change);
      show();
      line = line
        .catch(function () {})
        .then(raw)
        .then(function (s) {
          held = clean(s);
          s = lay(s, change);
          if (once && JSON.stringify(clean(s)) === JSON.stringify(held)) {
            return; /* too late, or it is there: nothing to repair, and what was read may be old by now */
          }
          var tick = { change: change, back: held.unskipped, at: Date.now(), who: localStorage.getItem("access_token") };
          return call(JSON.stringify(bare ? s : clean(s))).then(
            function () {
              held = clean(s);
              if (bare && !once && typeof change === "function") {
                fresh.push(tick);
                lookSoon();
              }
            },
            function (e) {
              /* It may be saved, and only the answer was lost: the profile is read once more. A change that would change nothing there is saved. */
              return raw().then(
                function (p) {
                  held = clean(p);
                  if (JSON.stringify(clean(lay(p, change))) !== JSON.stringify(held)) {
                    throw e;
                  }
                },
                function () {
                  throw e;
                },
              );
            },
          );
        })
        .finally(function () {
          done++;
          waiting.shift();
          show();
        });
      return line;
    },
  };
  held = Z.now;
  if (NATIVE) {
    Z.show(false);
  } else {
    apply();
    /* The usual layout is another one on a phone: a narrower window, a page made larger. */
    PHONE.addEventListener("change", apply);
    /* The key of the session may be an old one while the page opens: ZimaOS gets a new one, and we ask again. */
    (function again(left) {
      Z.load().catch(function () {
        if (left) {
          setTimeout(again, 5000, left - 1);
        }
      });
    })(5);
    document.addEventListener("visibilitychange", function () {
      if (!document.hidden && !document.querySelector(".gs-window[open]")) {
        Z.load().catch(function () {});
      }
    });
  }
  return Z;
})();
/* 2. The App Store tile asks what to install: from the store, or by ZimaOS's own "+" menu. */
/* The heading "Apps" with the "+" and the bar at the top are hidden by home.css only while the tile that replaces each is seen. */
(function () {
  if (GS.native) {
    return;
  }
  var KEY = '[data-app-key="zimaapp://system/app/com.zimaos.appstore"]',
    menu = null,
    back = null,
    pass = false,
    down = [0, 0];
  var root = document.documentElement.classList,
    TILE = ".apps-panel-app-card-item";
  root.add("gs-menu", "gs-nobar");
  function seen(key) {
    return [].some.call(document.querySelectorAll(key), function (t) {
      return t.offsetWidth > 0;
    });
  }
  setInterval(function () {
    if (document.hidden || !document.querySelector(TILE)) {
      return;
    }
    root.toggle("gs-menu", seen(KEY));
    root.toggle("gs-nobar", seen('[data-app-key="zimaapp://system/app/com.zimaos.settings"]'));
  }, 500);
  function plus() {
    var g = document.querySelector(".grid:has(>.apps-panel-app-card-item)"),
      h = g && g.previousElementSibling;
    return h && h.querySelector("button");
  }
  function shut() {
    if (menu) {
      menu.remove();
      menu = null;
      if (back && back.isConnected) {
        back.focus();
      }
      back = null;
    }
  }
  function own(n) {
    var b = plus(),
      left = 20;
    if (!b) {
      return;
    }
    if (b.getAttribute("aria-expanded") !== "true") {
      b.click();
    }
    (function look() {
      var box = document.getElementById(b.getAttribute("aria-controls") || ""),
        i = box && box.querySelectorAll("button")[n];
      if (i) {
        i.click();
      } else if (left-- > 0) {
        setTimeout(look, 50);
      }
    })();
  }
  function item(text, go) {
    var b = document.createElement("button");
    b.type = "button";
    b.textContent = text;
    b.addEventListener("click", function () {
      shut();
      go();
    });
    menu.append(b);
  }
  function open(tile, target) {
    shut();
    back = document.activeElement;
    menu = document.createElement("div");
    menu.className = "gs-install";
    item("App Store", function () {
      pass = true;
      target.click();
      pass = false;
    });
    item("Install Custom App", function () {
      own(0);
    });
    item("Add external link", function () {
      own(1);
    });
    document.body.append(menu);
    var r = tile.getBoundingClientRect(),
      w = menu.offsetWidth,
      h = menu.offsetHeight,
      y = r.bottom + 8;
    menu.style.left = Math.max(8, Math.min(r.left, innerWidth - w - 8)) + "px";
    menu.style.top = (y + h > innerHeight ? Math.max(8, r.top - h - 8) : y) + "px";
    menu.tabIndex = -1;
    menu.focus();
  }
  document.addEventListener(
    "pointerdown",
    function (e) {
      down = [e.clientX, e.clientY];
      if (menu && !menu.contains(e.target) && !e.target.closest(KEY)) {
        shut();
      }
    },
    true,
  );
  document.addEventListener("keydown", function (e) {
    if (e.key === "Escape") {
      shut();
    }
  });
  addEventListener("resize", shut);
  addEventListener("scroll", shut, true);
  document.addEventListener(
    "click",
    function (e) {
      var tile = !pass && e.target.closest && e.target.closest(KEY);
      if (!tile || !GS.on || !plus() || e.target.closest("button")) {
        return;
      }
      if (Math.abs(e.clientX - down[0]) + Math.abs(e.clientY - down[1]) > 8) {
        return;
      }
      e.preventDefault();
      e.stopImmediatePropagation();
      if (menu) {
        shut();
      } else {
        open(tile, e.target);
      }
    },
    true,
  );
})();
/* 3. One shape for every icon. A picture that fills its square is only cut to it; one whose corners are a little rounder gets them filled with its own colour; */
/* a circle, a shield, a house lie on a white plate. Told by the pixels, once for each picture. */
(function () {
  if (GS.native) {
    return;
  }
  var known = {},
    N = 48;
  function look(img) {
    var c = document.createElement("canvas"),
      x,
      d,
      full = 0,
      all = 0,
      r = N * 0.22,
      i,
      j,
      dx,
      dy,
      a,
      sum = [0, 0, 0, 0],
      b = [N, N, 0, 0];
    c.width = c.height = N;
    x = c.getContext("2d", { willReadFrequently: true });
    x.drawImage(img, 0, 0, N, N);
    d = x.getImageData(0, 0, N, N).data;
    for (j = 0; j < N; j++) {
      for (i = 0; i < N; i++) {
        dx = Math.max(r - i - 0.5, i + 0.5 - N + r, 0);
        dy = Math.max(r - j - 0.5, j + 0.5 - N + r, 0);
        a = d[(j * N + i) * 4 + 3];
        if (a > 60) {
          b = [Math.min(b[0], i), Math.min(b[1], j), Math.max(b[2], i + 1), Math.max(b[3], j + 1)];
        }
        if (dx * dx + dy * dy <= r * r) {
          all++;
          if (a > 200) {
            full++;
          }
        }
      }
    }
    if (full / all > 0.985) {
      return "";
    }
    /* A plate: as much edge as makes the picture itself four fifths of the square, whatever empty edge it has of its own. */
    if (full / all < 0.9) {
      return "plate " + Math.max(0, Math.round(50 - (39 * N) / Math.max(b[2] - b[0], b[3] - b[1], 1)));
    }
    [
      [N / 2, 2],
      [N / 2, N - 3],
      [2, N / 2],
      [N - 3, N / 2],
    ].forEach(function (p) {
      var k = (Math.floor(p[1]) * N + Math.floor(p[0])) * 4;
      if (d[k + 3] > 200) {
        sum[0] += d[k];
        sum[1] += d[k + 1];
        sum[2] += d[k + 2];
        sum[3]++;
      }
    });
    return sum[3]
      ? "rgb(" +
          [0, 1, 2]
            .map(function (k) {
              return Math.round(sum[k] / sum[3]);
            })
            .join(",") +
          ")"
      : "plate 8";
  }
  function shape(img) {
    var src = img.currentSrc || img.src,
      v;
    if (!src || !img.complete || !img.naturalWidth || img.dataset.gsShape === src) {
      return;
    }
    if (!(src in known)) {
      try {
        known[src] = look(img);
      } catch (e) {
        known[src] = "";
      }
    }
    v = known[src];
    img.dataset.gsShape = src;
    var plate = v.indexOf("plate ") === 0;
    if (plate) {
      img.dataset.gsPlate = "1";
    } else {
      delete img.dataset.gsPlate;
    }
    /* Used by home.css, so ZimaOS's own page (home.css switched off) has its own icons. */
    img.style.setProperty("--gs-fill", plate ? "#fff" : v || "transparent");
    img.style.setProperty("--gs-pad", plate ? v.slice(6) + "%" : "0");
  }
  document.addEventListener(
    "load",
    function (e) {
      var t = e.target;
      if (t.tagName === "IMG" && t.closest(".apps-panel-app-card-item")) {
        shape(t);
      }
    },
    true,
  );
  setInterval(function () {
    if (!document.hidden) {
      document.querySelectorAll(".apps-panel-app-card-item img").forEach(shape);
    }
  }, 2000);
})();
/* 4. The weather in the clock's card. From open-meteo.com, asked by the browser every half an hour and only after a city is chosen: no key, it gets only the place. No answer for an hour and a half: no weather. */
(function () {
  if (GS.native) {
    return;
  }
  var last = null,
    asked = 0,
    got = 0,
    at = "";
  function icon(c, day) {
    return c < 1
      ? day
        ? "☀️"
        : "🌙"
      : c < 3
        ? day
          ? "🌤️"
          : "☁️"
        : c < 4
          ? "☁️"
          : c < 50
            ? "🌫️"
            : c < 70 || (c > 79 && c < 83)
              ? "🌧️"
              : c < 90
                ? "🌨️"
                : "⛈️";
  }
  /* The air, on the scale of the USA: with your key for IQAir from its stations, else (or if they do not answer) from the model of Copernicus (CAMS) at open-meteo.com. */
  var air = null,
    breathed = 0,
    told = "",
    of = "";
  function breathe(p, key) {
    breathed = Date.now();
    var mine = of,
      opts = function () {
        return { referrerPolicy: "no-referrer", signal: AbortSignal.timeout && AbortSignal.timeout(15000) };
      };
    function good(n) {
      return typeof n === "number" && n >= 0 && n < 2000;
    }
    function put(n, model, where) {
      if (mine === of && good(n)) {
        air = { n: Math.round(n), model: model, where: where || "", at: Date.now() };
        draw();
        tell(model ? "model" : "stations");
      }
    }
    /* The open settings say where the figure comes from. */
    function tell(from) {
      if (mine === of && told !== from + GS.refusedKey) {
        told = from + GS.refusedKey;
        GS.airFrom = from;
        GS.news();
      }
    }
    function json(r) {
      return r.ok ? r.json() : null;
    }
    function model() {
      return fetch(
        "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=" + p.lat + "&longitude=" + p.lon + "&current=us_aqi",
        opts(),
      )
        .then(json)
        .then(function (d) {
          put(d && d.current && d.current.us_aqi, true);
        })
        .catch(function () {});
    }
    if (!key) {
      GS.refusedKey = false;
      model();
      return;
    }
    fetch("https://api.airvisual.com/v2/nearest_city?lat=" + p.lat + "&lon=" + p.lon + "&key=" + encodeURIComponent(key), opts())
      .then(function (r) {
        return r.json();
      })
      .then(function (d) {
        var x = d && d.status === "success" && d.data && d.data.current && d.data.current.pollution;
        if (mine !== of) {
          return;
        }
        GS.refusedKey = !!d && d.status === "fail" && /key/.test((d.data && d.data.message) || "");
        /* What the stations said more than three hours ago is not the air of now. */
        if (!x || !good(x.aqius) || !(Date.now() - Date.parse(x.ts) < 10800000)) {
          return model();
        }
        put(x.aqius, false, d.data.city);
      })
      .catch(model);
  }
  function deg(x) {
    return String(Math.round(x) || 0).replace("-", "−");
  }
  function ask(p) {
    asked = Date.now();
    var mine = at;
    fetch(
      "https://api.open-meteo.com/v1/forecast?latitude=" +
        p.lat +
        "&longitude=" +
        p.lon +
        "&current=temperature_2m,weather_code,is_day&daily=temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=1",
      { referrerPolicy: "no-referrer" },
    )
      .then(function (r) {
        return r.ok ? r.json() : null;
      })
      .then(function (d) {
        if (d && d.current && d.daily && mine === at) {
          last = d;
          got = Date.now();
          draw();
        }
      })
      .catch(function () {});
  }
  /* ZimaOS writes the date whole and in the language of its settings, which it does not tell: found by the name of today's weekday. */
  var TONGUES = "en ru uk pt de fr es it nl pl cs sk hu ro tr el sv da nb fi ja ko zh-CN zh-TW vi id".split(
    " ",
  );
  function short(text) {
    var now = new Date(),
      mine = TONGUES.filter(function (l) {
        return text.toLowerCase().indexOf(now.toLocaleDateString(l, { weekday: "long" }).toLowerCase()) >= 0;
      })[0];
    return !mine
      ? []
      : ["long", "short"].map(function (w) {
          return now.toLocaleDateString(mine, { weekday: w, month: "short", day: "numeric" });
        });
  }
  function draw() {
    if (document.hidden) {
      return;
    }
    var p = GS.on && GS.now.place,
      card = document.querySelector(".min-w-68.flex-col>.desktop-card-surface:first-child"),
      box;
    if (!card || !card.offsetWidth) {
      return;
    }
    if (p && at !== p.lat + "," + p.lon) {
      at = p.lat + "," + p.lon;
      last = null;
      asked = 0;
    }
    /* Until the profile has come nobody knows whether there is a key. */
    if (p && GS.known && of !== at + GS.now.air) {
      of = at + GS.now.air;
      air = null;
      GS.airFrom = told = "";
      breathed = 0;
    }
    if (p && Math.abs(Date.now() - asked) > 1800000) {
      ask(p);
    }
    if (p && of && Math.abs(Date.now() - breathed) > 1800000) {
      breathe(p, GS.now.air);
    }
    box = card.querySelector(".gs-weather");
    if (!p || !last || Math.abs(Date.now() - got) > 5400000) {
      if (box) {
        box.remove();
        card.classList.remove("gs-dated", "gs-skied");
      }
      return;
    }
    if (!box) {
      box = document.createElement("div");
      box.className = "gs-weather";
      card.append(box);
      card.classList.add("gs-skied");
    }
    /* Three lines of two: the time and the weather, the date and the range, the city and its air. The date is ZimaOS's own, made short to stand beside the range. */
    /* A date we cannot read stays as ZimaOS wrote it, over the whole line, and the range gives way. */
    var own = card.querySelector(".clock-state>.text-sm>span"),
      text = own ? own.textContent.trim() : "",
      sky =
        icon(last.current.weather_code, last.current.is_day) + " " + deg(last.current.temperature_2m) + "°",
      range = deg(last.daily.temperature_2m_min[0]) + " … " + deg(last.daily.temperature_2m_max[0]) + " °C",
      /* ZimaOS writes its date a second or two after the page: until then its place is kept free. */
      dateless = !text && performance.now() > 8000,
      fresh = air && Math.abs(Date.now() - air.at) < 5400000 ? air : null,
      town = (p.name || "").split(",")[0],
      key = [sky, text, range, dateless, card.offsetWidth, town, fresh && fresh.n + fresh.where + fresh.model].join("|"),
      dates;
    if (box.dataset.now === key) {
      return;
    }
    box.dataset.now = key;
    dates = text ? short(text) : [];
    function put(date, span) {
      box.replaceChildren.apply(
        box,
        [
          ["gs-sky", sky],
          ["gs-date", date],
          ["gs-span", span],
          ["gs-town", town],
          ["gs-air" + (!fresh || fresh.n <= 150 ? "" : fresh.n <= 200 ? " gs-warn" : " gs-bad"), fresh ? "AQI " + fresh.n + (fresh.model ? " model" : "") : ""],
        ]
          .filter(function (x) {
            return x[1];
          })
          .map(function (x) {
            return Object.assign(document.createElement("span"), { className: x[0], textContent: x[1] });
          }),
      );
      var e = box.querySelector(".gs-air"),
        a = box.querySelector(".gs-date"),
        b = box.querySelector(".gs-span");
      if (e) {
        e.title =
          "Air quality on the US scale: " + fresh.n + ", " +
          (fresh.n <= 50 ? "good" : fresh.n <= 100 ? "moderate" : fresh.n <= 150 ? "unhealthy for sensitive people" : fresh.n <= 200 ? "unhealthy" : fresh.n <= 300 ? "very unhealthy" : "hazardous") +
          (fresh.model ? ". Counted by a model, not measured" : ". Measured by stations" + (fresh.where ? " in " + fresh.where : "") + ", IQAir");
      }
      return !a || !b || a.offsetWidth + b.offsetWidth + 8 <= box.clientWidth;
    }
    var fits = dates.some(function (d) {
      return put(d, range);
    });
    if (!fits) {
      put("", dateless ? range : "");
    }
    card.classList.toggle("gs-dated", fits);
  }
  setInterval(draw, 1000);
  GS.listen(draw);
})();
/* 5. One grid for the widgets and the apps. Every widget is a tile of one cell or two; the figures come from "tidyhome live". */
/* Colour says whether something must be done: orange in the next days, red now, grey could not be checked; a green dot is fine. Ordinary work is plain text. */
/* The figures stop for half a minute, or do not come in 5 seconds: ZimaOS's own page is back. */
(function () {
  if (GS.native) {
    return;
  }
  var BUILD = "@BUILD@",
    root = document.documentElement.classList,
    box = null,
    foot = null,
    data = null,
    came = 0,
    read = 0,
    beat = 0,
    failed = 0,
    refused = { of: "", at: 0 },
    busy = false,
    first = 0,
    quick = 0,
    asked = 0,
    tries = 0,
    seen = {},
    hot = 0,
    drawn = "",
    open = null,
    packs = {},
    part = "",
    quiet = false,
    heard = {};
  root.add("gs-grid");
  function el(cls, text, kids) {
    var e = document.createElement("div");
    e.className = cls;
    if (text) {
      e.textContent = text;
    }
    (kids || []).forEach(function (k) {
      if (k) {
        e.append(k);
      }
    });
    return e;
  }
  /* White, or the colour of what is wrong. "text": what stands in it instead of the percentage. */
  function ring(value, level, text) {
    var n = "http://www.w3.org/2000/svg",
      svg = document.createElementNS(n, "svg");
    svg.setAttribute("viewBox", "-3 -3 38 38");
    svg.setAttribute("aria-hidden", "true");
    [
      ["#ffffff33", 75],
      [
        { warn: "#ffb02e", bad: "#ff7a70", grey: "#b9b4aa" }[level] || "#ece7dd",
        Math.max(0, Math.min(100, value || 0)) * 0.75,
      ],
    ].forEach(function (p) {
      if (!p[1]) {
        return;
      }
      var c = document.createElementNS(n, "circle");
      c.setAttribute("cx", 16);
      c.setAttribute("cy", 16);
      c.setAttribute("r", 16);
      c.setAttribute("pathLength", 100);
      c.setAttribute("stroke", p[0]);
      c.setAttribute("stroke-dasharray", p[1] + " 100");
      svg.append(c);
    });
    var num = el("gs-num", text || (value === null ? "—" : String(value)));
    if (!text && value !== null) {
      num.append(Object.assign(document.createElement("small"), { textContent: "%" }));
    }
    return el("gs-ring", "", [svg, num]);
  }
  /* Each figure has the scale that answers its question. How much is left: a bar, with a mark where it gets tight. */
  function bar(value, level, mark) {
    var fill = el("gs-fill-in"),
      e = el("gs-bar" + (level && level !== "ok" ? " gs-" + level : ""), "", [fill]);
    fill.style.width = Math.max(0, Math.min(100, value || 0)) + "%";
    if (mark > 0 && mark < 100) {
      e.append(el("gs-mark"));
      e.lastChild.style.left = mark + "%";
    }
    return e;
  }
  function sketch(box, parts) {
    var n = "http://www.w3.org/2000/svg",
      svg = document.createElementNS(n, "svg");
    svg.setAttribute("viewBox", box);
    svg.setAttribute("aria-hidden", "true");
    parts.forEach(function (p) {
      var e = document.createElementNS(n, p[0]);
      Object.keys(p[1]).forEach(function (k) {
        e.setAttribute(k, p[1][k]);
      });
      svg.append(e);
    });
    return svg;
  }
  /* Where it is going: the last ten minutes, as far as this page has seen them. A pause is a gap, not a line across it. */
  var STEP = 10,
    STEPS = 60,
    past = {};
  /* Kept in the tab, or every reload would begin the line anew. */
  try {
    past = JSON.parse(sessionStorage.getItem("gs-past")) || {};
  } catch (e) {}
  function keep(id, value, t) {
    var list = (past[id] = Array.isArray(past[id]) ? past[id] : []),
      at = Math.floor(t / 1e6 / STEP),
      last = list[list.length - 1];
    if (typeof value !== "number") {
      return;
    }
    if (last && last.at > at) {
      list.length = 0;
      last = null;
    }
    if (last && last.at === at) {
      last.sum += value;
      last.n++;
    } else {
      list.push({ at: at, sum: value, n: 1 });
    }
    while (list.length && list[0].at <= at - STEPS) {
      list.shift();
    }
    if (!last || last.at !== at) {
      try {
        sessionStorage.setItem("gs-past", JSON.stringify(past));
      } catch (e) {}
    }
  }
  /* "least": a scale never finer than this, or the noise of an idle server would look like work. */
  function trend(id, least, level) {
    var list = past[id] || [],
      end = list.length ? list[list.length - 1].at : 0,
      top = list.reduce(function (m, x) {
        return Math.max(m, x.sum / x.n);
      }, least),
      before = null,
      way = list
        .map(function (x) {
          var to = before !== null && x.at - before < 3 ? "L" : "M",
            at = (100 - ((end - x.at) * 100) / (STEPS - 1)).toFixed(1) + " " + (22 - (x.sum / x.n / top) * 20).toFixed(1);
          before = x.at;
          return to + at + (to === "M" ? "h.01" : "");
        })
        .join(""),
      svg = sketch("0 0 100 24", [
        ["path", { d: "M0 23.5H100", class: "gs-floor" }],
        ["path", { d: way || "M0 0", class: "gs-trend" }],
      ]);
    svg.setAttribute("preserveAspectRatio", "none");
    return el("gs-graph" + (level && level !== "ok" ? " gs-" + level : ""), "", [svg]);
  }
  /* What is stored: a battery. */
  function battery(charge, level) {
    return el("gs-battery" + (level && level !== "ok" ? " gs-" + level : ""), "", [
      sketch("0 0 64 26", [
        ["rect", { x: 1.5, y: 1.5, width: 54, height: 23, rx: 5, class: "gs-shell" }],
        ["path", { d: "M60.5 10v6", class: "gs-shell" }],
        ["rect", { x: 5.5, y: 5.5, width: (Math.max(0, Math.min(100, charge || 0)) * 0.46).toFixed(1), height: 15, rx: 2, class: "gs-charge" }],
      ]),
    ]);
  }
  /* Every figure in one style: one decimal below 10, none from there on; "58%" together, "3.4 TB" and "38 °C" apart. */
  function short(n) {
    return n >= 9.95 ? String(Math.round(n)) : n >= 0.05 ? n.toFixed(1) : "0";
  }
  function size(b) {
    return b >= 9.995e11 ? short(b / 1e12) + " TB" : short(b / 1e9) + " GB";
  }
  /* Files in bytes, the network in bits, as everybody writes them; the word beside the figure says which it is. */
  function rate(b) {
    return b >= 1e6 ? short(b / 1e6) + " MB/s" : Math.round(b / 1e3) + " kB/s";
  }
  function mbit(b) {
    return short((b * 8) / 1e6);
  }
  function hour(d) {
    return ("0" + d.getHours()).slice(-2) + ":" + ("0" + d.getMinutes()).slice(-2);
  }
  function stamp(ms) {
    var d = new Date(ms);
    return hour(d) + ":" + ("0" + d.getSeconds()).slice(-2);
  }
  /* "Now" by the clock of the server, in seconds: what it tells of was dated by that clock, and the one here may be wrong. */
  function today() {
    return data ? data.t / 1e6 : Date.now() / 1000;
  }
  function day(d) {
    return d.toDateString() === new Date(today() * 1000).toDateString()
      ? ""
      : d.getDate() + " " + d.toLocaleString("en", { month: "short" });
  }
  function clock(t) {
    var d = new Date(t * 1000),
      w = day(d);
    return hour(d) + (w ? " on " + w : "");
  }
  /* How long ago: hours up to three days, then days. */
  function age(t) {
    var h = Math.max(0, Math.floor((today() - t) / 3600));
    return h < 72 ? h + " h" : Math.floor(h / 24) + " days";
  }
  /* A verdict: its words, its level ("ok", "warn", "bad", "grey"). "OK" is a dot, all the rest is said in words. */
  function dot(v) {
    var e = v && el("gs-badge gs-dot gs-" + v[1]);
    if (e) {
      e.title = v[0];
      e.setAttribute("role", "img");
      e.setAttribute("aria-label", v[0]);
    }
    return e;
  }
  function badge(v) {
    return v && (v[1] === "ok" ? dot(v) : el("gs-badge gs-" + v[1], v[0]));
  }
  /* An answer to a question: always a word; "Not checked" is a grey one. The lamp before it is drawn by who asks. */
  function answer(v, tight) {
    return el("gs-answer" + (tight && v[0].length > 8 ? " gs-long" : "") + (v[1] === "grey" ? " gs-dim" : ""), v[0]);
  }
  /* A name in two parts: the first gives way when there is no room, the last word (or six letters) stays. */
  function halves(name) {
    var end = name.length > 12 ? (/ \S{1,7}$/.exec(name) || /.{6}$/u.exec(name)).index : name.length;
    return [name.slice(0, end), name.slice(end)].filter(Boolean).map(function (x) {
      return Object.assign(document.createElement("span"), { textContent: x });
    });
  }
  /* Under the scale there are two lines. The dot stands before the name, in every tile the same; a fault takes the place of the note, in words: a colour alone says nothing to who does not see it. */
  function under(name, note, v) {
    var bad = v && v[1] !== "ok";
    return [
      el("gs-label", "", [dot(v), el("gs-name", "", halves(name))]),
      el("gs-note" + (bad ? " gs-badge gs-" + v[1] : ""), bad ? v[0] : note),
    ];
  }
  var OK = ["OK", "ok"],
    CLEAR = ["Yes", "ok"],
    GREY = ["Not checked", "grey"],
    RANK = { ok: 0, grey: 1, warn: 2, bad: 3 };
  function worst() {
    return [].reduce.call(
      arguments,
      function (a, b) {
        return !a || (b && RANK[b[1]] > RANK[a[1]]) ? b : a;
      },
      null,
    );
  }
  function faults(list) {
    return list.filter(function (v) {
      return v && v[1] !== "ok";
    });
  }
  /* A tile: made once, filled again only when what it shows has changed. A click opens its panel. */
  function tile(id, place, what, fill, cells) {
    if (quiet) {
      return;
    }
    var t = seen[id],
      now = JSON.stringify(what);
    if (!t) {
      t = seen[id] = { e: el("gs-tile gs-go desktop-card-surface text-surface-0"), now: null };
      t.e.dataset.gsTile = id;
      t.e.tabIndex = 0;
      t.e.setAttribute("role", "button");
      t.e.setAttribute("aria-haspopup", "dialog");
      t.e.addEventListener("click", function () {
        panel(id);
      });
      t.e.addEventListener("keydown", function (k) {
        if (k.target === t.e && (k.key === "Enter" || k.key === " ")) {
          k.preventDefault();
          panel(id);
        }
      });
      box.append(t.e);
    }
    t.live = true;
    t.part = part;
    t.place = place;
    t.cells = cells || 1;
    t.e.classList.toggle("gs-wide", cells > 1);
    if (t.now === now) {
      return;
    }
    t.now = now;
    t.e.replaceChildren.apply(t.e, fill().filter(Boolean));
  }
  /* What a widget has to say, also one taken off the screen: from this come the line above the grid and the panel of the tile. */
  /* "says": its verdicts, "rows": its figures, "act": the way to ZimaOS's own window, [the words of the button, what it does], "about": paragraphs under them. */
  function hear(id, o) {
    heard[id] = {
      name: o.name,
      part: part,
      says: (o.says || []).filter(Boolean),
      rows: (o.rows || []).filter(Boolean),
      act: o.act,
      about: (o.about || []).filter(Boolean),
    };
  }
  /* What a tile says to who does not see it, and under the pointer. */
  function label(id, parts, says) {
    var e = seen[id].e,
      words = function (list) {
        return list.map(function (x) {
          return x[0];
        });
      };
    e.setAttribute("aria-label", parts.concat(words(says)).filter(Boolean).join(", "));
    e.title = parts.slice(1, 2).concat(words(faults(says))).filter(Boolean).join(". ");
  }
  /* A figure, its scale, its name. The worst verdict is written under it, and its dot stands before the name. */
  /* A bar tells of room alone, so it takes a colour only when room is what is wrong; the dot and the words tell the rest. */
  /* "told": for the ear, in place of the note, where the figure is not the percentage. "scale": draws it; without one it is a ring, and that is for what runs towards an end: a copy, a rebuild. */
  function round(id, place, o) {
    hear(id, o);
    var says = heard[id].says,
      v = worst.apply(null, says);
    tile(id, place, [o.name, o.value, o.figure, o.note, o.mark, o.trend ? data.t : 0, says], function () {
      var r = o.scale
        ? el("gs-gauge", "", [el("gs-num", o.value === null ? "—" : o.figure || o.value + "%"), o.scale(v && v[1])])
        : ring(o.value, v && v[1]);
      label(id, [o.name, o.value === null ? "" : o.value + "% " + o.what, o.told || o.note], says);
      return [r].concat(under(o.name, o.note, v));
    });
  }
  function native(n) {
    var c = document.querySelector(".min-w-68.flex-col");
    return c && c.children[n];
  }
  /* ZimaOS's own System card (which app takes how much) and its Storage window open from our panels. On a phone it has no such column: there they are not offered. */
  function storage() {
    var s = native(3),
      b = s && s.querySelector("button");
    if (b) {
      b.click();
    }
  }
  function system(id) {
    var s = native(1),
      b,
      r,
      w = 272,
      what = id.toUpperCase();
    if (!s || !seen[id]) {
      return;
    }
    b = s.querySelector("button");
    if (b && s.querySelector(".max-h-0")) {
      b.click();
    }
    r = seen[id].e.getBoundingClientRect();
    s.style.left = Math.max(8, Math.min(r.left, innerWidth - w - 8)) + "px";
    s.style.top = Math.max(8, Math.min(r.bottom + 8, innerHeight - 520)) + "px";
    root.add("gs-system");
    /* The list by processor or by memory: the last such word in the card is its tab. */
    setTimeout(function () {
      var t = [].filter
        .call(s.querySelectorAll("*"), function (x) {
          return !x.children.length && x.textContent.trim() === what;
        })
        .pop();
      if (t) {
        t.click();
      }
    }, 60);
  }
  document.addEventListener(
    "pointerdown",
    function (e) {
      if (root.contains("gs-system") && !(native(1) || document.body).contains(e.target)) {
        root.remove("gs-system");
      }
    },
    true,
  );
  document.addEventListener("keydown", function (e) {
    if (e.key === "Escape") {
      root.remove("gs-system");
    }
  });
  function added(k) {
    return k.kind !== "sys";
  }
  /* A verdict: words, level, what the line on a phone has room to add, what to do about it, and whether the words begin with a name. */
  function disks(list, n) {
    var count = {};
    list.forEach(function (k) {
      var id = k.kind + (count[k.kind] || ""),
        v = k.used,
        raid = k.kind === "raid";
      count[k.kind] = (count[k.kind] || 0) + 1;
      /* What the disk says of itself (SMART), for an array the worst of its disks. Many USB boxes do not pass it on: then nothing is claimed. */
      /* A disk that never told is not "ok", whatever stands there. */
      var health = {
        ok: k.asked === 0 ? null : OK,
        hot: [
          "Hot, " + k.temp + " °C",
          "warn",
          "",
          "Look at the fan and the dust, and give the disk some air.",
        ],
        sectors: [
          "Bad sectors",
          "warn",
          "",
          "Some places on the disk cannot be read. Copy what you cannot lose, and plan to replace it.",
        ],
        worn: ["Worn out", "warn", "", "It has written as much as it was made for. Plan to replace it."],
        /* No spare copy and a failing disk: whoever pulls a disk out now loses everything. */
        failing: raid
          ? [
              "Replace a disk",
              "bad",
              "",
              k.state === "degraded"
                ? "A disk that is left fails its own test. Copy what you cannot lose now, before you take any disk out."
                : "A disk of the array fails its own test. Replace it while the others are well.",
            ]
          : [
              "Disk is failing",
              "bad",
              "",
              "Its own test says so. Copy what you cannot lose now, then replace it.",
            ],
      }[k.health];
      var room =
        v === null
          ? k.silent
            ? [
                "No answer",
                raid ? "bad" : "warn",
                "",
                "It is connected but does not reply. Look at its cable and its power.",
              ]
            : [
                "Not mounted",
                raid ? "bad" : "warn",
                "",
                "ZimaOS does not have it open, so its files cannot be reached.",
              ]
          : k.room === "full"
            ? [
                "Almost full",
                "bad",
                size(k.free) + " left",
                k.kind === "sys"
                  ? "The apps live here, and they stop when it is full. Delete or move something now."
                  : "Delete or move something now.",
              ]
            : k.room === "filling"
              ? ["Filling up", "warn", size(k.free) + " left", "There is time, but think of what to delete or to move."]
              : null;
      var mirror = {
        degraded: [
          "Disk missing",
          "bad",
          "",
          "The array has no spare copy now. If one more disk goes, the files go with it.",
        ],
        rebuild: [
          "Rebuilding",
          "warn",
          "",
          "The array is making its spare copy again. Until it is done, do not take a disk out.",
        ],
        unknown: ["Not checked", "grey", "", "The array gave no answer."],
        ok: OK,
      }[k.state];
      /* An array is fine when both have answered: the array itself and its disks. */
      if (raid && (!health || !mirror)) {
        health = health === OK ? null : health;
        mirror = mirror === OK ? null : mirror;
      }
      var told = k.asked > 0 && today() - k.asked > 3600,
        again = raid && k.state === "rebuild" && typeof k.pct === "number";
      round(id, n, {
        name: k.name,
        value: again ? k.pct : v,
        what: again ? "rebuilt" : "used",
        figure: v === null ? "" : size(k.free),
        told: v === null ? "" : size(k.free) + " free",
        mark: k.mark,
        /* While it makes its spare copy again, the question is when that ends: a ring. */
        scale: again
          ? null
          : function () {
              return bar(v, room && room[1], k.mark);
            },
        note: v === null ? "" : "free, " + v + "% used",
        says: [health, mirror, room],
        rows: [
          v !== null && ["Free", size(k.free) + ", " + v + "% used"],
          k.temp > 0 && [raid ? "Warmest disk" : "Temperature", k.temp + " °C"],
          (k.asked === 0 || !k.health || k.health === "unknown") && [
            "Health unknown",
            raid ? "its disks do not tell" : "the disk does not tell",
          ],
          told && ["Health asked", age(k.asked) + " ago"],
        ],
        about: [told && "A disk that sleeps is not woken to be asked."],
        act: native(3) && ["Open storage", storage],
      });
    });
  }
  /* Your own backup: its verdicts, the weightiest first. A copy that is too old is told while a new one runs, too. */
  function copies(b) {
    var t = b.at * 1000,
      runs = b.pct !== null,
      late = b.at > 0 && today() - b.at > b.hours * 3600;
    return b.at === null
      ? [["Not checked", "grey", "", "The file that your backup touches could not be read in time, or its time lies ahead."]]
      : [
          late && [
            age(b.at) + " old",
            "bad",
            "limit is " + b.hours + " h",
            "The last good copy ended at " +
              clock(t / 1000) +
              ", the limit is " +
              b.hours +
              " h. Look at why " +
              (runs ? "it was late." : "it does not run."),
          ],
          b.lost &&
            !runs && [
              "Broke off",
              "warn",
              b.was ? "at " + clock(b.was) : "",
              "The last run" +
                (b.was ? " at " + clock(b.was) : "") +
                " ended without the sign of success. Look at its log.",
            ],
          b.stuck !== null && [
            "Stuck at " + b.stuck + "%",
            "warn",
            "",
            "It has not said for 10 minutes or longer how far it is, and has not ended well since. Look at its log.",
          ],
          !b.at &&
            !runs && [
              "No backup yet",
              "warn",
              "",
              "The file that your backup touches when it has ended well is not there.",
            ],
          b.blind && ["Not checked", "grey", "", "The file where your backup writes how far it is could not be read in time."],
          b.at > 0 && !late && !runs && !b.lost && !b.blind && b.stuck === null && OK,
        ].filter(Boolean);
  }
  /* May the server be restarted: the word, and every reason for it, the weightiest first. Green only when all that was asked has answered and nothing speaks against it. */
  function restart(d, wait) {
    var w = d.now,
      night = d.tidy || {},
      stop = [],
      dark = [],
      care = [],
      asked = function (name, lost) {
        if (lost) {
          dark.push([name, "not checked"]);
        }
      };
    if (d.ups && (" " + d.ups.status + " ").indexOf(" OB ") >= 0) {
      stop.push(["On battery", d.ups.since ? "since " + clock(d.ups.since) : "no mains"]);
    }
    w.jobs.forEach(function (j) {
      stop.push([JOBS[j.k] || j.k, j.pct !== null ? j.pct + "%" : "running"]);
    });
    if (d.tidy && d.tidy.moving) {
      stop.push(["App update", app(d.tidy.moving)]);
    }
    if (d.backup && d.backup.pct !== null) {
      stop.push(["Backup", d.backup.pct + "%"]);
    }
    if (w.macs) {
      stop.push(["Time Machine", w.macs + (w.macs === 1 ? " Mac" : " Macs")]);
    }
    if (d.watching) {
      stop.push(["Jellyfin", d.watching + " watching"]);
    }
    if (w.moving > 0) {
      stop.push(["Files moving", rate(w.moving)]);
    }
    if (d.backup && d.backup.stuck !== null) {
      dark.push(["Backup", "stuck at " + d.backup.stuck + "%"]);
    } else if (d.backup && d.backup.lost && d.backup.pct === null) {
      dark.push(["Backup", "broke off"]);
    }
    asked("Backup", d.backup && (d.backup.at === null || d.backup.blind) && d.backup.pct === null);
    asked("RAID", w.lost);
    asked("ZimaOS update", w.ota === "unknown");
    /* A night that did not end well, or none for two days though updates are on: nobody knows how the apps stand. Before the first night nothing is asked. */
    asked("App updates", night.update === 1 && (!night.state || night.state === "unknown" || (night.state === "down" && night.why)));
    asked("Time Machine", w.macs === null);
    asked("Jellyfin", d.watching === null);
    asked("UPS", d.ups && !d.ups.status);
    /* Such a disk may not come back after a restart, but it cannot be replaced without one: a warning, no ban. */
    d.disks.forEach(function (k) {
      asked(k.name, k.silent || (k.state === "unknown" && !w.lost));
      if (k.health === "failing") {
        care.push([k.name, "disk is failing"]);
      }
      if (k.state === "degraded") {
        care.push([k.name, "disk missing"]);
      }
    });
    return {
      say: stop.length
        ? ["Not now", ""]
        : dark.length
          ? GREY
          : wait
            ? ["Checking", ""]
            : care.length
              ? ["Take care", "warn"]
              : CLEAR,
      why: stop.concat(dark, care),
    };
  }
  var draw = {
    cpu: function (d, n) {
      var c = d.cpu || {},
        v = typeof c.busy === "number" ? c.busy : null;
      if (v === null || v < 90) {
        hot = 0;
      } else if (!hot) {
        hot = Date.now();
      }
      var long = hot && Date.now() - hot > 60000;
      round("cpu", n, {
        name: "CPU",
        value: v,
        what: "busy",
        trend: true,
        scale: function (level) {
          return trend("cpu", 25, level);
        },
        note: c.temp
          ? (c.watt !== null && c.watt !== undefined ? c.watt + " W · " : "") + c.temp + " °C"
          : "",
        says: [
          c.temp >= 90
            ? ["Too hot, " + c.temp + " °C", "bad", "", "It may slow down to save itself. Look at the fan and the dust."]
            : c.temp >= 80
              ? ["Hot, " + c.temp + " °C", "warn", "", "Look at the fan and the dust."]
              : long
                ? ["Busy", "warn", "", "Something has kept it at work for more than a minute."]
                : v === null
                  ? null
                  : OK,
        ],
        rows: [
          v !== null && ["Load", v + "%"],
          c.temp && ["Temperature", c.temp + " °C"],
          c.watt !== null && c.watt !== undefined && ["Power", c.watt + " W"],
        ],
        act: native(1) && ["Which apps use it", system],
      });
    },
    ram: function (d, n) {
      var r = d.ram || {},
        v = typeof r.used === "number" ? r.used : null;
      round("ram", n, {
        name: "RAM",
        value: v,
        what: "used",
        figure: v === null ? "" : size(r.free),
        told: v === null ? "" : size(r.free) + " free",
        scale: function (level) {
          return bar(v, level);
        },
        note: v === null ? "" : "free, " + v + "% used",
        says: [
          v === null
            ? null
            : v >= 90
              ? ["Almost full", "warn", "", "If apps begin to stop by themselves, this is why."]
              : OK,
        ],
        rows: [v !== null && ["Free", size(r.free) + ", " + v + "% used"]],
        act: native(1) && ["Which apps use it", system],
      });
    },
    /* The storage the server is born with, where ZimaOS keeps the apps: it fills up unseen, so it has a place of its own. */
    own: function (d, n) {
      disks(
        d.disks.filter(function (k) {
          return !added(k);
        }),
        n,
      );
    },
    disks: function (d, n) {
      disks(d.disks.filter(added), n);
    },
    ups: function (d, n) {
      var u = d.ups;
      if (!u) {
        return;
      }
      var s = " " + u.status + " ",
        is = function (w) {
          return s.indexOf(" " + w + " ") >= 0;
        },
        out = is("OB"),
        /* Mains back and the battery still low is no reason to shut down. Not every UPS tells its charge and its load: null. */
        low = is("FSD") || (out && (is("LB") || (u.charge !== null && u.charge <= 30)));
      var v = !u.status
        ? ["No answer", "grey", "", "The program that asks the UPS got no reply. Look at its cable."]
        : low
          ? ["Almost empty", "bad", "", "Shut the server down now: soon it will go off by itself."]
          : out
            ? [
                "On battery" + (u.since ? " " + hour(new Date(u.since * 1000)) : ""),
                "warn",
                "",
                "There is no mains. The server runs until the battery is empty.",
              ]
            : is("RB")
              ? ["Replace battery", "warn", "", "The UPS says that its battery is worn out."]
              : is("OVER")
                ? ["Overloaded", "warn", "", "More hangs on it than it can carry."]
                : is("OL") && !is("BYPASS") && !is("OFF") && !is("ALARM")
                  ? OK
                  : [u.status.slice(0, 16), "warn", "", "The UPS gives this state itself."];
      round("ups", n, {
        name: "UPS",
        value: u.status ? u.charge : null,
        what: "charged",
        scale: function (level) {
          return battery(u.charge, level);
        },
        note: !u.status
          ? ""
          : out
            ? u.since
              ? "since " + clock(u.since)
              : "no mains"
            : u.charge !== null && u.charge < 100
              ? "charging"
              : u.load === null
                ? "on mains"
                : "load " + u.load + "%",
        says: [v],
        rows: u.status
          ? [
              ["Battery", u.charge === null ? "Not told" : u.charge + "%"],
              u.load !== null && ["Load", u.load + "%"],
              u.volt > 0 && ["Mains", u.volt + " V"],
              out && u.since > 0 && ["On battery since", clock(u.since)],
            ]
          : [],
      });
    },
    /* May the server be restarted, may the USB disk be taken out: two answers side by side, each with its reasons under it. */
    now: function (d, n) {
      var w = d.now,
        ask = "Safe to restart",
        out = "Safe to unplug USB";
      /* Where there is no room for "Safe to unplug USB" it is "Unplug USB" (home.css). */
      function question(name) {
        var cut = name === out ? [out, "Unplug USB"] : [name];
        return el(
          "gs-note",
          "",
          cut.map(function (x, i) {
            return Object.assign(document.createElement("span"), { textContent: x, className: i ? "gs-brief" : "" });
          }),
        );
      }
      function half(name, v, why, two) {
        return el("gs-ask", "", [lamp(v), question(name), answer(v, two), why && el("gs-why", why)]);
      }
      /* Steady green: you may. A slow flicker, as of a disk at work: not now. Steady orange: take care. An empty one: not known. The words beside it say the same. */
      function lamp(v) {
        var e = el("gs-lamp" + (v[1] === "ok" ? " gs-ok" : v[1] === "warn" ? " gs-warn" : v[1] === "grey" || v[0] === "Checking" ? "" : " gs-work"));
        e.setAttribute("aria-hidden", "true");
        return e;
      }
      function put(may, short, usb) {
        tile(
          "now",
          n,
          [may, short, usb],
          function () {
            label("now", ["Restart", "", ask + ": " + may[0], short, usb && out + ": " + usb[0], usb && usb[2]], []);
            return [
              el("gs-asks" + (usb ? " gs-both" : ""), "", [
                half(ask, may, short, usb),
                usb && half(out, usb, usb[2], usb),
              ]),
            ];
          },
          2,
        );
      }
      if (!w) {
        hear("now", { name: "Restart", rows: [[ask, GREY[0]]] });
        put(GREY, "", null);
        return;
      }
      /* A look at the server older than 15 seconds (it looks every 10) gives no go-ahead. */
      var wait = w.moving === null || !((d.t - w.at) / 1000 + Date.now() - came < 15000),
        may = restart(d, wait),
        why = may.why;
      var usb = !w.usb
        ? null
        : w.usb === "busy" || d.watching > 0
          ? ["No", "", w.usb === "busy" ? "USB disk in use" : "Jellyfin: " + d.watching + " watching"]
          : wait
            ? ["Checking", "", ""]
            : w.usb === "free"
              ? d.watching === null
                ? GREY.concat("Jellyfin gave no answer")
                : ["Yes", "ok", "Nothing uses the USB disk"]
              : w.usb === "unknown"
                ? GREY.concat("USB disk gave no answer")
                : ["Checking", "", ""];
      /* On the tile as much as there is room for (home.css cuts it with dots); all of it is in the panel. */
      var short = why.length
        ? why
            .map(function (x) {
              return may.say === GREY && x[1] === "not checked"
                ? x[0]
                : x[0] + (x[1].indexOf("since ") === 0 ? " " : ": ") + x[1];
            })
            .join("; ")
        : may.say === CLEAR
          ? "Nothing in the way"
          : "Looking at the server";
      hear("now", {
        name: "Restart",
        rows: [[ask, may.say[0]]].concat(why, usb ? [[out, usb[0]]] : []),
        about: [
          "Looked at " +
            stamp(w.at / 1000) +
            ": arrays and disks, ZimaOS updates, " +
            (d.tidy && d.tidy.update !== undefined ? "app updates, " : "") +
            "Time Machine, Jellyfin, files moving, the UPS" +
            (d.backup ? ", your backup." : "; no backup is set up.") +
            " Other apps are not asked.",
          usb && "USB: eject the disk in ZimaOS before you pull it out. “Yes” only says that nothing uses it now.",
        ],
      });
      put(may.say, short, usb);
    },
    net: function (d, n) {
      /* The finest scale is 5 Mbit/s: a quiet network draws a quiet line. */
      function flow(way, id, now) {
        return el("gs-flow", "", [el("gs-num", way + " " + mbit(now)), trend(id, 625e3)]);
      }
      var x = d.net,
        v = x.up
          ? x.out === false
            ? [
                "No internet",
                "warn",
                "",
                "Your network is there, but the address of INTERNET_CHECK gave no answer. Look at the router, then ask your provider.",
              ]
            : OK
          : [
              "No connection",
              "warn",
              "",
              "The server knows no way out of its network. Look at the cable and the router.",
            ],
        rows = [
          ["Speed", "↓ " + mbit(d.rx) + "   ↑ " + mbit(d.tx) + " Mbit/s"],
          ["Since start", "↓ " + size(x.rx) + "   ↑ " + size(x.tx)],
          x.link > 0 && ["Link", x.link >= 1000 ? x.link / 1000 + " Gbit/s" : x.link + " Mbit/s"],
          typeof x.out === "boolean" && ["Internet", x.out ? "answers" : "no answer"],
        ].filter(Boolean);
      hear("net", { name: "Network", says: [v], rows: rows });
      tile(
        "net",
        n,
        [rows, v, d.t],
        function () {
          var bad = v[1] !== "ok";
          label("net", ["Network", "", "down " + mbit(d.rx) + ", up " + mbit(d.tx) + " Mbit/s"], [v]);
          return [
            el("gs-head", "", [
              el("gs-label", "", [dot(v), el("gs-name", "Network")]),
              bad ? badge(v) : el("gs-note", "Mbit/s"),
            ]),
            flow("↓", "rx", d.rx),
            flow("↑", "tx", d.tx),
          ];
        },
        2,
      );
    },
    /* A file that your own backup touches when it has ended well (BACKUP_STAMP), and one where it writes how far it is (BACKUP_PROGRESS). */
    backup: function (d, n) {
      if (!d.backup) {
        return;
      }
      var b = d.backup,
        t = new Date(b.at * 1000),
        says = copies(b),
        v = worst.apply(null, says),
        /* One for each night, the last one at the right: 1, a copy was made; 0, none; null, nobody looked. */
        week = b.hours <= 48 && Array.isArray(b.week) && b.week.length === 7 ? b.week : null,
        mac = d.tidy && d.tidy.macs > 0 ? d.tidy.macs : 0,
        count = function (x) {
          return week.filter(function (y) {
            return y === x;
          }).length;
        },
        rows = [
          b.at > 0 && ["The last good copy", clock(b.at)],
          b.pct !== null && ["Copying now", b.pct + "%"],
          week && ["Last 7 nights", count(1) + " with a copy" + (count(0) ? ", " + count(0) + " without" : "") + (count(null) ? ", " + count(null) + " not known" : "")],
          mac && ["Time Machine, as of last night", clock(mac)],
          ["Limit", b.hours + " h"],
        ];
      /* A ring only while it copies: then it has something to measure. */
      if (b.pct !== null) {
        round("backup", n, {
          name: "Backup",
          value: b.pct,
          what: "copied",
          note: "copying now",
          says: says,
          rows: rows,
        });
        return;
      }
      hear("backup", { name: "Backup", says: says, rows: rows });
      tile("backup", n, [b.at, says, day(t), week], function () {
        /* A fault takes the place of the day under the name: then the day stands above, or an hour of last week would be read as today's. */
        var bare = v && v[1] !== "ok" && day(t),
          when = el("gs-gauge", "", [
            el("gs-num", b.at ? bare || hour(t) : b.at === null ? "—" : "never"),
            week &&
              el(
                "gs-week",
                "",
                week.map(function (x) {
                  return el(x === 1 ? "gs-made" : x === 0 ? "gs-missed" : "");
                }),
              ),
          ]),
          note = b.at ? day(t) || "today" : "";
        label("backup", ["Backup", "", b.at ? "last good copy " + clock(b.at) : "", week && "a good copy in " + count(1) + " of the last 7 nights"], says);
        return [when].concat(under("Backup", note, v));
      });
    },
    /* The night: updates of apps and the clean-up. A good night is a dot; what was left alone is said, or a quiet "OK" would hide that nothing is cleaned. Which apps are not updated stands in the settings: it is no news. */
    tidy: function (d, n) {
      if (d.tidy === undefined) {
        return;
      }
      var t = d.tidy || {},
        says = nights(t),
        till = untouched(t),
        on = t.state !== "off",
        news = says.indexOf(SILENT) < 0 && on;
      hear("tidy", {
        name: "Tidy",
        says: says,
        rows: [
          t.state === "busy" && ["Now", t.moving ? "updating " + app(t.moving) : doing(t) || "at work"],
          news && t.at > 0 && ["Last night", clock(t.at)],
          news && t.updated && t.updated.length > 0 && ["Updated", t.updated.map(function (id) { return app(id); }).join(", ")],
          news && t.took > 0 && ["Freed that night", size(t.took)],
          /* It stands on the widget Backup; here only for who has none. */
          news && !d.backup && t.macs > 0 && ["Time Machine, as of last night", clock(t.macs)],
          news && ["Freed" + (t.since > 0 ? " since " + (day(new Date(t.since * 1000)) || "today") : ""), freed(t.freed)],
        ],
        about: [
          (!on ? "When it is on, it " : t.update === 1 ? "At night it " : "Each night it ") +
            (t.update === 1 ? "keeps your apps up to date, each at most once a week, then " : "") +
            "clears old Docker images, build leftovers and very large logs of apps" +
            (t.days === 0 ? "." : ", and what has lain long enough in the network trash."),
          on && t.health === 1 && "Before that it looks at the disks and at the Time Machine copies. What it sees: sudo /etc/tidyhome/tidyhome tidy health",
          soon(t),
          on && t.update === 1 && "Which apps it leaves as they are, and why: settings, the tile Home screen.",
          on && t.update === 0 && "Apps are not updated: UPDATE=0 in /etc/tidyhome/settings.conf.",
          news && till && "Nothing leaves the network trash before " + till + ".",
          on && "To switch it off: sudo /etc/tidyhome/tidyhome tidy off",
        ],
      });
      /* While it works it says at what; it is not "fine" yet, so there is no dot then. */
      var work = t.state === "busy",
        note = work ? (t.moving ? app(t.moving) : doing(t) || "at work") : news && t.at > 0 && t.state !== "unknown" && !t.why ? "done " + (day(new Date(t.at * 1000)) || hour(new Date(t.at * 1000))) : "";
      tile("tidy", n, [says, note], function () {
        var v = worst.apply(null, says);
        label("tidy", ["Tidy", "", note], says);
        return [el("gs-gauge gs-spray" + (work ? " gs-work" : ""), "", [drawing(SPRAY)])].concat(
          under("Tidy", note, work && v && v[1] === "ok" ? null : v),
        );
      });
    },
  };
  var SILENT = [
      "No news",
      "grey",
      "",
      "The night service had no night yet, or has told nothing for two days. To look at it: sudo /etc/tidyhome/tidyhome tidy",
    ],
    /* A spray bottle and a gleam: wiped, and tidy. */
    SPRAY =
      "M8 9.5h6l1.500 3.500v7a1.500 1.500 0 0 1-1.500 1.500H8A1.500 1.500 0 0 1 6.500 20v-7zM9 9.500v-3h4v3M7 3h7.500v3.500h-5L7 5zM14.500 4.800h2M20 8c.3 1.500.8 2 2.300 2.300-1.500.3-2 .8-2.300 2.300-.3-1.500-.8-2-2.300-2.300 1.500-.3 2-.8 2.300-2.300z",
    /* What it is at, in the words of src/tidy (NIGHT_AT). */
    STEPS_OF = { health: "checking disks", updates: "updating apps", images: "old images", builds: "build leftovers", logs: "app logs", trash: "network trash", copies: "old copies", fetched: "old images", look: "last look" };
  function doing(t) {
    return GS.own(STEPS_OF, t.step) && STEPS_OF[t.step];
  }
  /* An app that is down is told whatever else there is to say. */
  function nights(t) {
    var left = t.left || [],
      unfinished = ["Not finished", "warn", "", t.why || "To look at it: sudo /etc/tidyhome/tidyhome tidy"],
      say = {
        ok: null,
        busy: null,
        off: ["Off", "grey", "", "To switch it on: sudo /etc/tidyhome/tidyhome tidy on"],
        unknown: unfinished,
        down: t.why && unfinished,
        stale: null,
      },
      is = function (word) {
        return t.state === word || (t[word] || []).length > 0;
      },
      all = [
        is("down") && about("down", "bad", t.down, fell),
        GS.own(say, t.state) ? say[t.state] : SILENT,
        is("stale") &&
          about("behind", "warn", t.stale, function (names) {
            return behind(names, t);
          }),
      ].filter(Boolean);
    if (left.length && t.state !== "off" && all.indexOf(SILENT) < 0) {
      all.push([left.length + " left alone", "grey", "", left.join("\n")]);
    }
    return faults(all).length ? all : [OK];
  }
  function fell(names) {
    return names.length > 1
      ? names.join(", ") + ": they did not come back after an update, and neither did their former versions. Look at their logs in ZimaOS."
      : (names[0] || "An app") + " did not come back after an update, and neither did its former version. Look at its log in ZimaOS.";
  }
  function behind(names, t) {
    var why = (t.stale || [])
      .map(function (id, i) {
        return GS.own(t.reasons, id) && [names[i], t.reasons[id]];
      })
      .filter(Boolean);
    return names.length > 1
      ? "They could not be updated for days." +
          (why.length ? " The last reasons:" : "") +
          why
            .map(function (x) {
              return "\n" + x[0] + ": " + x[1];
            })
            .join("")
      : (names[0] || "An app") + " could not be updated for days." + (why.length ? " The last reason: " + why[0][1] + "." : "");
  }
  /* The night of the first updates, while it is still ahead: a day to say no. */
  function soon(t) {
    var left = t.update === 1 && t.state !== "off" ? t.first - today() : 0;
    return left > 0 ? "Apps will update themselves from " + (left < 86400 ? "tonight" : "tomorrow night") + "." : "";
  }
  /* The network trash is left alone for as many days as settings.conf says, and never for less than 30 after installation. */
  /* A service before 1.3.2 does not tell the days. */
  function month(t) {
    return Math.max(t.days === undefined ? 30 : t.days, 30);
  }
  /* The day when they end; "" when they are over, or when the trash is never touched. About a year ahead it needs its year, or it reads as an earlier day. */
  function untouched(t) {
    var end = t.since + month(t) * 86400,
      d = new Date(end * 1000),
      far = end - today() > 335 * 86400 && d.getFullYear() !== new Date(today() * 1000).getFullYear();
    return t.days !== 0 && t.since > 0 && end > today() ? (day(d) || "tonight") + (far ? " " + d.getFullYear() : "") : "";
  }
  /* One app by its name; of several the number, and the names under it, as "tell" puts them. "named": the words begin with a name, the line above the grid keeps its letters. */
  function about(word, level, ids, tell) {
    var names = (ids || []).map(function (id) {
      return app(id);
    });
    return Object.assign(
      [(names.length > 1 ? names.length + " apps are " : (names.length ? app(ids[0], 16) : "An app") + " is ") + word, level, "", tell(names)],
      { named: names.length === 1 },
    );
  }
  /* A night may free little: megabytes are said here, too. */
  function freed(b) {
    return b >= 9.995e8 ? size(b) : b >= 5e5 ? Math.round(b / 1e6) + " MB" : b > 0 ? "under 1 MB" : "nothing";
  }
  var JOBS = { check: "RAID check", rebuild: "RAID rebuild", system: "ZimaOS update" };
  /* The tiles: an app that does not answer; null: Docker was asked and kept silent. An attribute, drawn by home.css. */
  function marks(d) {
    document.querySelectorAll("[data-app-key]").forEach(function (t) {
      var id = t.dataset.appKey.split("/").pop(),
        app = t.dataset.appKey.indexOf("v2app/") >= 0,
        m = "";
      if (d && app) {
        m = !d.down ? "Not checked" : d.down.indexOf(id) >= 0 ? "No answer" : "";
      }
      if ((t.dataset.gsMark || "") === m) {
        return;
      }
      if (m) {
        t.dataset.gsMark = m;
      } else {
        delete t.dataset.gsMark;
      }
    });
  }
  /* The name of an app by the id in the figures. One that is written from the right is set apart, or it would turn the words beside it. "room": cut to so many letters, where the words after it must still be seen. */
  function app(id, room) {
    var img = document.querySelector('[data-app-key$="v2app/' + CSS.escape(id) + '"] img'),
      name = GS.title((img && img.alt) || "") || id,
      letters = Array.from(name);
    if (room && letters.length > room) {
      name =
        letters
          .slice(0, room - 1)
          .join("")
          .trim() + "…";
    }
    return /[\u0590-\u08ff\ufb1d-\ufdff\ufe70-\ufefc]/.test(name) ? "\u2068" + name + "\u2069" : name;
  }
  /* The line above the grid: what the owner must do something about, the red first; nothing when all is well. */
  /* It stands where ZimaOS's bar was, so the grid does not move (home.css). A busy processor and a full memory pass by themselves: not here. */
  function alarm(d) {
    (d.down || []).forEach(function (id) {
      part = "";
      hear("app:" + id, {
        name: app(id),
        says: [
          [
            "No answer",
            "warn",
            "",
            "It starts again and again, reports that it is not well, or a part of it has stopped. Look at its log in ZimaOS.",
          ],
        ],
      });
    });
    var all = Object.keys(heard)
        .map(function (id) {
          var v = worst.apply(null, heard[id].says);
          /* Without the degrees: they change all the time, and the line would be read out anew each time. */
          return { id: id, name: plain(heard[id].name), v: v && [v[0].replace(/, \d+ °C$/, "")].concat(v.slice(1)), named: !!v && v.named };
        })
        .filter(function (x) {
          return x.v && (x.v[1] === "bad" || (x.v[1] === "warn" && x.id !== "cpu")) && x.id !== "ram";
        })
        .sort(function (a, b) {
          return RANK[b.v[1]] - RANK[a.v[1]];
        }),
      few = all.length > 4 ? all.slice(0, 3) : all,
      now = JSON.stringify(all),
      e = box.querySelector(".gs-alerts");
    if (!all.length) {
      if (e) {
        e.remove();
      }
      return;
    }
    /* A name may have a colon of its own; the line has one, after the name. The panel tells the name as it is. */
    function plain(name) {
      return name.replace(/\s*:\s*/g, " ").trim();
    }
    function low(x) {
      return x.named ? plain(x.v[0]) : x.v[0].charAt(0).toLowerCase() + x.v[0].slice(1);
    }
    function told(x) {
      return x.name + ": " + low(x);
    }
    /* "more" is for the wide row of a phone only (home.css). */
    function chip(name, text, more, v, id) {
      var b = button("gs-alert gs-" + v[1], "", function () {
        panel(id);
      });
      [name, text, more].forEach(function (x, i) {
        if (x) {
          b.append(Object.assign(document.createElement("span"), { textContent: x, className: i > 1 ? "gs-extra" : "" }));
        }
      });
      b.dataset.gsOf = id;
      if (id === "all") {
        b.dataset.gsAll = "";
      }
      b.title = name + text + more;
      return b;
    }
    /* What the last row holds: the widgets by name, the apps by their number. */
    function rest(list) {
      var apps = list.filter(function (x) {
          return x.id.indexOf("app:") === 0;
        }),
        names = list
          .filter(function (x) {
            return apps.length < 2 || apps.indexOf(x) < 0;
          })
          .map(function (x) {
            return x.name;
          });
      return names.concat(apps.length > 1 ? apps.length + " apps" : []).join(", ");
    }
    heard.all = {
      name: "Needs attention",
      says: all.map(function (x) {
        return [told(x), x.v[1], "", x.v[3]];
      }),
      rows: [],
    };
    if (!e) {
      e = el("gs-alerts");
      e.setAttribute("role", "region");
      e.setAttribute("aria-live", "polite");
      e.setAttribute("aria-label", "Needs attention");
      box.prepend(e);
    }
    if (e.dataset.now === now) {
      return;
    }
    e.dataset.now = now;
    var held = e.contains(document.activeElement) && document.activeElement.dataset.gsOf;
    e.replaceChildren.apply(
      e,
      few
        .map(function (x) {
          return chip(x.name + ":", " " + low(x), x.v[2] ? ", " + x.v[2] : "", x.v, x.id);
        })
        .concat(
          all.length > few.length
            ? chip(
                all.length - few.length + " more",
                "",
                ": " + rest(all.slice(few.length)),
                all[few.length].v,
                "all",
              )
            : [],
        ),
    );
    if (held) {
      (
        [].filter.call(e.children, function (b) {
          return b.dataset.gsOf === held;
        })[0] || e.firstChild
      ).focus();
    }
  }
  /* The panel of a tile: all its verdicts with what to do, all its figures, and what can be done without dragging. By a click, a touch or the keyboard. */
  function shut() {
    var e = open && open.e;
    open = null;
    if (e) {
      e.close();
      e.remove();
    }
  }
  function panel(id) {
    shut();
    var e = document.createElement("dialog"),
      x = button("gs-close", "×", shut);
    x.setAttribute("aria-label", "Close");
    e.className = "gs-window gs-details";
    e.append(el("gs-title", "", [document.createElement("h2"), x]), el("gs-facts"), el("gs-acts"));
    e.addEventListener("close", function () {
      if (open && open.e === e) {
        shut();
      }
    });
    e.addEventListener("click", function (k) {
      if (k.target === e) {
        shut();
      }
    });
    open = { id: id, e: e, name: heard[id] && heard[id].name };
    facing();
    if (open) {
      document.body.append(e);
      e.showModal();
    }
  }
  /* Filled again with every new look at the server; a button under a finger or with the focus stays. */
  function facing() {
    var f = open && heard[open.id],
      id = open && open.id,
      e = open && open.e,
      facts,
      acts;
    if (!open) {
      return;
    }
    /* The disks are numbered: one was pulled out, and another has its number now. */
    if (!f || (f.part === "disks" && f.name !== open.name)) {
      shut();
      return;
    }
    e.setAttribute("aria-label", f.name);
    e.querySelector("h2").textContent = f.name;
    facts = JSON.stringify([f.says, f.rows, f.about]);
    if (open.facts !== facts) {
      open.facts = facts;
      e.querySelector(".gs-facts").replaceChildren.apply(
        e.querySelector(".gs-facts"),
        faults(f.says)
          .sort(function (a, b) {
            return RANK[b[1]] - RANK[a[1]];
          })
          .map(function (v) {
            var d = el("gs-fault", "", [el("gs-badge gs-dot gs-" + v[1]), el("", v[0])]);
            return el("", "", [d, v[3] && el(v[3].indexOf("\n") < 0 ? "gs-hint" : "gs-hint gs-lines", v[3])]);
          })
          .concat(
            f.rows.map(function (r) {
              return el("gs-row", "", [el("", r[0]), el("", r[1])]);
            }),
            (f.about || []).map(function (x) {
              return el("gs-hint gs-small", x);
            }),
          ),
      );
    }
    var here = !!seen[id],
      block = GS.blocks().filter(function (b) {
        return b.ids.indexOf(f.part) >= 0;
      })[0],
      kin = Object.keys(seen).filter(function (k) {
        return seen[k].part === f.part;
      }).length,
      all = [];
    var main = function () {
      shut();
      f.act[1](id);
    };
    if (f.act && (here || f.act[1] === storage)) {
      all.push([f.act[0], main]);
    }
    if (f.part && !here) {
      all.push([
        "Put on the screen",
        mine(function () {
          shut();
          GS.save(GS.flip("off", [f.part])).catch(lost);
        }),
      ]);
    }
    if (here && block) {
      var joined = live(block).length > 1,
        next = !joined && beside(block);
      all.push(
        [
          "Move back",
          mine(function () {
            step(f.part, -1);
          }),
        ],
        [
          "Move forward",
          mine(function () {
            step(f.part, 1);
          }),
        ],
      );
      if (next) {
        all.push([
          "Join with " + title(next),
          mine(function () {
            join(f.part);
          }),
        ]);
      }
      if (joined) {
        all.push([
          "Separate",
          mine(function () {
            apart(f.part);
          }),
        ]);
      }
      all.push([
        kin > 1 ? "Remove all disks" : "Remove",
        mine(function () {
          shut();
          GS.save(GS.flip("off", [f.part], true)).catch(lost);
          stock();
          tray.querySelector("button").focus();
        }),
      ]);
    }
    acts = all
      .map(function (a) {
        return a[0];
      })
      .join();
    if (open && open.acts !== acts) {
      open.acts = acts;
      /* The focus stays on the button with the same words, or else in the same place. */
      var row = e.querySelector(".gs-acts"),
        held = [].indexOf.call(row.children, document.activeElement),
        word = held >= 0 && document.activeElement.textContent;
      row.replaceChildren.apply(
        row,
        all.map(function (a) {
          return button(a[1] === main ? "gs-main" : "", a[0], a[1]);
        }),
      );
      if (held >= 0) {
        (
          [].filter.call(row.children, function (x) {
            return x.textContent === word;
          })[0] ||
          row.children[Math.min(held, row.children.length - 1)] ||
          e.querySelector("button")
        ).focus();
      }
    }
  }
  /* A change of the layout saves all of it: before the profile is read it would lay the usual one over yours. It is asked again, so the next try works. */
  function ready() {
    if (!GS.known) {
      GS.load().catch(function () {
        tell("Your settings did not load, so widgets cannot be moved now.");
      });
    }
    return GS.known;
  }
  function mine(go) {
    return function () {
      if (ready()) {
        go();
      }
    };
  }
  /* The blocks that can be seen. */
  function shown(all) {
    var clock = native(0);
    return all.filter(function (b) {
      return b.ids[0] === "clock" ? clock && clock.offsetWidth : live(b).length;
    });
  }
  function holds(all, id) {
    return all.filter(function (b) {
      return b.ids.indexOf(id) >= 0;
    })[0];
  }
  /* The card that a widget can be joined with: the one before it, or else the one after it. Never the clock. */
  function beside(b, all) {
    var list = shown(all || GS.blocks()).filter(function (x) {
        return x.ids[0] !== "clock";
      }),
      i = list.indexOf(holds(list, b.ids[0]));
    return list[i - 1] || list[i + 1];
  }
  /* A card by the names of its widgets. */
  function title(b) {
    var n = live(b).map(function (id) {
      return GS.names[id].split(",")[0];
    });
    return n.length > 3
      ? n.slice(0, 2).join(", ") + " and " + (n.length - 2) + " more"
      : n.join(", ").replace(/, ([^,]*)$/, " and $1");
  }
  function join(id) {
    var all = GS.blocks(),
      b = holds(all, id),
      n = beside(b, all);
    if (n) {
      n.ids = all.indexOf(n) < all.indexOf(b) ? n.ids.concat(b.ids) : b.ids.concat(n.ids);
      all.splice(all.indexOf(b), 1);
      GS.arrange(all).catch(lost);
    }
  }
  /* A widget one place back or forward: first inside its card, from the edge of it the whole card, past the next one or else past the next app that is seen. */
  function step(id, by) {
    var all = GS.blocks(),
      apps = document.querySelectorAll(".grid>.apps-panel-app-card-item"),
      view = shown(all),
      b = holds(view, id),
      n = view[view.indexOf(b) + by],
      inside = live(b),
      peer = inside[inside.indexOf(id) + by],
      at;
    if (peer) {
      b.ids.splice(b.ids.indexOf(id), 1);
      b.ids.splice(b.ids.indexOf(peer) + (by > 0 ? 1 : 0), 0, id);
    } else if (n && n.at === b.at) {
      all.splice(all.indexOf(b), 1);
      all.splice(all.indexOf(n) + (by > 0 ? 1 : 0), 0, b);
    } else {
      at = Math.min(b.at, apps.length);
      do {
        at += by;
      } while (at > 0 && at < apps.length && !apps[by > 0 ? at - 1 : at].offsetWidth);
      if (at < 0 || at > apps.length) {
        return;
      }
      b.at = at;
    }
    GS.arrange(all).catch(lost);
  }
  /* Out of its block: a card of its own beside it. */
  function apart(id) {
    var all = GS.blocks(),
      b = holds(all, id);
    b.ids = b.ids.filter(function (x) {
      return x !== id;
    });
    all.splice(all.indexOf(b) + 1, 0, { ids: [id], at: b.at });
    GS.arrange(all).catch(lost);
  }
  /* How many cells stand in a row now. */
  function columns() {
    var c = getComputedStyle(box.parentElement),
      gap = Number.parseFloat(c.columnGap) || 0,
      cell = Number.parseFloat(c.gridTemplateColumns) || 118;
    if (matchMedia("(max-width:640px)").matches) {
      return GS.now.size === "l" || matchMedia("(max-width:359px)").matches ? 2 : 3;
    }
    return Math.max(
      2,
      Math.floor(
        (Number.parseFloat(c.width) -
          Number.parseFloat(c.paddingLeft) -
          Number.parseFloat(c.paddingRight) +
          gap) /
          (cell + gap),
      ),
    );
  }
  /* The rows that tiles of one and two cells, or cards of w by h, take in w columns: laid as the grid itself lays them. */
  function rows(list, w) {
    var used = {},
      h = 0;
    list.forEach(function (t) {
      var a = Math.min(w, t.w || t.cells),
        b = t.h || 1;
      for (var i = 0; ; i++) {
        var x = i % w,
          y = (i - x) / w,
          ok = x + a <= w;
        for (var k = 0; ok && k < a * b; k++) {
          ok = !used[x + (k % a) + "," + (y + (k - (k % a)) / a)];
        }
        if (!ok) {
          continue;
        }
        for (k = 0; k < a * b; k++) {
          used[x + (k % a) + "," + (y + (k - (k % a)) / a)] = true;
        }
        h = Math.max(h, y + b);
        return;
      }
    });
    return h;
  }
  /* Joined widgets stand on one card with no borders inside. Its shape: as few empty cells as can be, rather wide than high. */
  function shape(list, most) {
    /* Lists side by side in one line where there is room; round ones in a square. */
    var flat = list.every(function (t) {
        return t.cells > 1;
      }),
      best = null,
      sum = list.reduce(function (n, t) {
        return n + t.cells;
      }, 0);
    for (
      var w = list.some(function (t) {
        return t.cells > 1;
      })
        ? 2
        : 1;
      w <= Math.min(most, 4);
      w++
    ) {
      var h = rows(list, w),
        cost = w * h - sum + (flat ? h / 10 : h > w ? 2 * (h - w) : (w - h) / 10);
      if (!best || cost < best.cost) {
        best = { w: w, h: h, cost: cost };
      }
    }
    return best;
  }
  function pack() {
    var g = el("gs-grip", "⠿");
    g.title = "Move the whole block";
    return el("gs-pack desktop-card-surface text-surface-0", "", [g]);
  }
  /* The Tab key goes in the order of the page, so our own cards stand there as they are seen. ZimaOS's own elements are never moved. */
  function queue(parent, kids) {
    var same = [].filter
      .call(parent.children, function (e) {
        return kids.indexOf(e) >= 0;
      })
      .every(function (e, i) {
        return e === kids[i];
      });
    if (!same && !grab) {
      parent.append.apply(parent, kids);
    }
  }
  function arrange() {
    var most = columns(),
      left = {},
      all = [],
      cards = [],
      focus = document.activeElement,
      ringed = focus && focus.matches(":focus-visible"),
      wide = GS.phone.matches && GS.usual();
    GS.blocks().forEach(function (b) {
      var ids = b.ids,
        list = [];
      ids.forEach(function (id) {
        Object.keys(seen).forEach(function (k) {
          if (seen[k].part === id) {
            list.push(seen[k]);
          }
        });
      });
      if (!list.length) {
        return;
      }
      var alone = list.length < 2,
        s = shape(list, most),
        card = box;
      /* On a phone nothing stands beside a list, so it takes the whole row. */
      if (alone && wide && list[0].cells > 1) {
        s.w = most;
      }
      if (!alone) {
        card = packs[ids[0]] || (packs[ids[0]] = pack());
        left[ids[0]] = true;
        if (card.parentElement !== box) {
          box.append(card);
        }
        card.classList.toggle(
          "gs-stack",
          s.w < 4 &&
            list.every(function (t) {
              return t.cells > 1;
            }),
        );
        card.style.order = b.order;
        card.style.gridArea = "span " + s.h + "/span " + s.w;
        card.style.gridTemplate = "repeat(" + s.h + ",minmax(0,1fr))/repeat(" + s.w + ",minmax(0,1fr))";
      }
      list.forEach(function (t) {
        t.e.style.order = alone ? b.order : t.place;
        t.e.style.gridColumn = alone && s.w > t.cells ? "span " + s.w : "";
        t.e.classList.toggle("desktop-card-surface", alone);
        if (t.e.parentElement !== card) {
          card.append(t.e);
        }
      });
      if (!alone) {
        queue(
          card,
          list.map(function (t) {
            return t.e;
          }),
        );
      }
      cards.push(alone ? list[0].e : card);
      all.push([b.order, s.w, s.h]);
    });
    queue(box, cards);
    Object.keys(packs).forEach(function (k) {
      if (!left[k]) {
        packs[k].remove();
        delete packs[k];
      }
    });
    /* An element that is moved in the page loses the focus. */
    if (focus && focus !== document.activeElement && box.contains(focus)) {
      focus.focus({ preventScroll: true, focusVisible: ringed });
    }
    return all;
  }
  /* The apps begin a row of their own: a widget more or less moves no app to another column. The cells left over by the widgets are taken by empty ones, or the grid would put apps there. */
  /* Not when you have put a widget among the apps: then the order is yours. */
  function fill(all) {
    var w = columns(),
      list = all.map(function (x) {
        return { order: x[0], w: x[1], h: x[2] };
      }),
      clock = native(0),
      have = box.querySelectorAll(".gs-fill"),
      left = 0,
      f;
    if (clock && clock.offsetWidth) {
      GS.blocks().forEach(function (b) {
        if (b.ids[0] === "clock") {
          list.push({ order: b.order, w: 2, h: 1 });
        }
      });
    }
    /* What else ZimaOS has above its apps: the search field, the heading with the "+", a banner. */
    box.parentElement
      .querySelectorAll(
        ":scope>.relative>.mb-4:has(>.desktop-card-surface>input),:scope>.relative>.py-4>.mb-2,:scope>.relative>.relative:has(#ysk-swiper-container)",
      )
      .forEach(function (e) {
        if (e.offsetWidth && getComputedStyle(e).position !== "absolute") {
          list.push({ order: 0, w: e.matches(".mb-4") ? 2 : w, h: 1 });
        }
      });
    if (
      !list.some(function (x) {
        return x.order > 0 && x.order < 999000;
      })
    ) {
      list = list
        .filter(function (x) {
          return x.order <= 0;
        })
        .sort(function (a, b) {
          return a.order - b.order;
        });
      left =
        w * rows(list, w) -
        list.reduce(function (n, x) {
          return n + Math.min(w, x.w) * x.h;
        }, 0);
    }
    for (var i = have.length; i > left; i--) {
      have[i - 1].remove();
    }
    for (i = have.length; i < left; i++) {
      f = el("gs-fill");
      f.setAttribute("aria-hidden", "true");
      /* Before the cards, after a reload as on the first visit. After a reload Chrome brought the page to another place when the order was another one; it seems to look for the element it showed before by its number among its neighbours. */
      box.prepend(f);
    }
  }
  /* Before the figures come, the same cards as the last time stand empty: nothing jumps when they do. */
  function empty() {
    var all = [],
      most = columns();
    try {
      all = JSON.parse(localStorage.getItem("gs-cards")) || [];
    } catch (e) {}
    all = (Array.isArray(all) ? all : [])
      .slice(0, 20)
      .filter(Array.isArray)
      .map(function (x) {
        return [Number(x[0]) || 0, Math.min(most, Number(x[1]) || 1), Math.min(9, Number(x[2]) || 1)];
      });
    all.forEach(function (x) {
      var c = el("gs-blank gs-tile desktop-card-surface");
      c.style.order = x[0];
      c.style.gridArea = "span " + x[2] + "/span " + x[1];
      box.append(c);
    });
    if (all.length) {
      fill(all);
    }
  }
  /* For the settings: the clock of the server, and when the updates begin. */
  /* A choice is dated by it. This window may have slept on old figures while another one chose: what has passed since they came is added, or the later of two choices would bear the older date. */
  GS.today = function () {
    return today() + (data ? Math.max(0, Date.now() - read) / 1000 : 0);
  };
  GS.soon = function () {
    return GS.tidy ? soon(GS.tidy) : "";
  };
  function show() {
    if (!box) {
      return;
    }
    if (!data) {
      return;
    }
    var s = GS.now;
    if (box.classList.contains("gs-empty")) {
      box.classList.remove("gs-empty");
      box.querySelectorAll(".gs-blank").forEach(function (e) {
        e.remove();
      });
    }
    Object.keys(seen).forEach(function (k) {
      seen[k].live = false;
    });
    heard = {};
    [].concat
      .apply(
        [],
        GS.blocks().map(function (b) {
          return b.ids;
        }),
      )
      .forEach(function (id, i) {
        if (draw[id]) {
          part = id;
          quiet = s.off.indexOf(id) >= 0;
          draw[id](data, i - 100);
        }
      });
    tellNights(data.tidy);
    Object.keys(seen).forEach(function (k) {
      if (!seen[k].live) {
        seen[k].e.remove();
        delete seen[k];
      }
    });
    var cards = arrange(),
      set = JSON.stringify(cards);
    fill(cards);
    if (set !== drawn) {
      drawn = set;
      try {
        localStorage.setItem("gs-cards", set);
      } catch (e) {}
    }
    marks(data);
    alarm(data);
    facing();
  }
  /* The page is loaded again, once for each reason, and not under an open window. */
  function reload(name, reason) {
    if (
      !reason ||
      document.querySelector('[role="dialog"],dialog[open],.gs-install') ||
      root.contains("gs-system") ||
      root.contains("gs-drag")
    ) {
      return;
    }
    try {
      if (sessionStorage.getItem(name) === reason) {
        return;
      }
      sessionStorage.setItem(name, reason);
    } catch (e) {
      return;
    }
    location.reload();
  }
  /* "late": nobody has read for a while, so the figures may have lain there for up to 10 seconds. The server makes them only while they are read: the first answer after a pause is empty, the next one comes in a second. */
  function ask() {
    var t = Date.now(),
      late = t - asked > 5000 ? 10000 : 0;
    if (busy || t - asked < (data || tries > 20 ? 1900 : 250)) {
      return;
    }
    busy = true;
    asked = t;
    tries++;
    GS.figures()
      .then(function (d) {
        if (d && d.disks && d.net && (!data || d.t !== data.t)) {
          data = d;
          keep("cpu", d.cpu && d.cpu.busy, d.t);
          keep("rx", d.rx, d.t);
          keep("tx", d.tx, d.t);
          read = Date.now();
          came = read - late;
          GS.absent = ["ups", "backup"].filter(function (x) {
            return !d[x];
          });
          GS.nobackup = d.backup === null;
          /* {update: 1} alone: updates are on, and no news for two days. */
          var was = JSON.stringify(GS.tidy);
          GS.tidy = d.tidy && !d.tidy.state ? null : d.tidy;
          if (JSON.stringify(GS.tidy) !== was) {
            GS.news();
          }
          if (!d.disks.some(added)) {
            GS.absent.push("disks");
          }
          /* null is an answer, too: no news. An older service has no such figure at all. */
          if (d.tidy === undefined) {
            GS.absent.push("tidy");
          }
        }
      })
      .then(
        function () {
          refused.at = 0;
        },
        function (e) {
          var t = localStorage.getItem("access_token") || "";
          if (e.message !== "401" || !t) {
            refused.at = 0;
          } else if (!refused.at || refused.of !== t) {
            refused = { of: t, at: Date.now() };
          }
        },
      )
      .finally(function () {
        busy = false;
      });
  }
  /* What is told once for all devices: before the first night of updates that apps update themselves, and that there is a clean-up. One at a time, in this order: only the first of the two has a date after which it comes too late. */
  /* A word is shown only after the profile has kept that it was. From then on it is "unread" until "Got it": it leaves the page together with the widgets and comes back with them. The tab remembers that, too, or a page that loads itself again would lose it. */
  var word = null,
    asking = false,
    WORDS = [
      { key: "toldUpdates", mark: "gs-word-updates", text: soon, part: "updates" },
      { key: "told", mark: "gs-word", text: firstWord },
    ];
  WORDS.forEach(function (w) {
    w.unread = noted(w);
  });
  function tellNights(t) {
    if (!t || ["ok", "busy", "unknown", "down", "stale"].indexOf(t.state) < 0) {
      hush();
      return;
    }
    if (!GS.known || asking) {
      return;
    }
    /* One that could not be kept does not hold up the other. */
    var w = WORDS.filter(function (x) {
      return (GS.now[x.key] ? x.unread : !x.asked || (x.again && Date.now() > x.again)) && x.text(t);
    })[0];
    if (w && w.unread && GS.now[w.key]) {
      say(w, w.text(t));
      return;
    }
    hush();
    /* Not behind an open window: it would be noted as told, and nobody has seen it. */
    if (!w || document.querySelector(".gs-window[open], .gs-details[open]")) {
      return;
    }
    w.asked = asking = true;
    w.again = 0;
    w.unread = false;
    GS.load()
      .then(function () {
        if (GS.now[w.key]) {
          return;
        }
        /* Before the profile: the page may be loaded again while the answer is on its way. */
        var change = {};
        change[w.key] = true;
        note(w, true);
        return GS.save(change, true).then(function () {
          w.unread = true;
        });
      })
      .catch(function () {
        /* A page may lie open for weeks: it is tried again, but not every second. */
        w.again = Date.now() + 300000;
      })
      .finally(function () {
        asking = false;
      });
  }
  function say(w, text) {
    if (word && word.of !== w) {
      hush();
    }
    if (!word) {
      word = { of: w, e: el("gs-word" + (w.part ? " gs-choice" : ""), "", [el("")]) };
      word.e.append(
        w.part
          ? el("gs-ways", "", [
              button("gs-got gs-quiet", "Settings", function () {
                /* Read is what was seen: the window may have nothing to show, if the profile does not load. */
                GS.open(w.part, function () {
                  got(w);
                });
              }),
              gotIt(w),
            ])
          : gotIt(w),
      );
      word.e.setAttribute("role", "status");
      document.body.append(word.e);
    }
    /* "Tomorrow night" becomes "tonight" while it stands there. */
    if (word.e.firstChild.textContent !== text) {
      word.e.firstChild.textContent = text;
    }
  }
  function gotIt(w) {
    return button("gs-got", "Got it", function () {
      got(w);
    });
  }
  function got(w) {
    w.unread = false;
    note(w, false);
    hush();
  }
  /* A browser may refuse the storage of the tab: then the word outlives an outage, but not a reload. */
  function noted(w) {
    try {
      return sessionStorage.getItem(w.mark) === "unread";
    } catch (e) {
      return false;
    }
  }
  function note(w, on) {
    try {
      if (on) {
        sessionStorage.setItem(w.mark, "unread");
      } else {
        sessionStorage.removeItem(w.mark);
      }
    } catch (e) {}
  }
  function firstWord(t) {
    var till = untouched(t),
      first = month(t) + " days after installation",
      trash =
        t.since > 0 && !till
          ? "it takes what has lain there long enough, and empty folders"
          : "nothing goes " + (till ? "before " + till + ", " : "in the first ") + first;
    return (
      "Tidy cleans up at night: old Docker images, build leftovers and very large logs of apps." +
      (t.days === 0 ? "" : " From the network trash " + trash + ".") +
      " To switch it off: sudo /etc/tidyhome/tidyhome tidy off"
    );
  }
  function hush() {
    if (word) {
      word.e.remove();
      word = null;
    }
  }
  function off() {
    hush();
    drop(false);
    close();
    shut();
    GS.shut();
    var s = native(1);
    if (s) {
      s.style.left = s.style.top = "";
    }
    marks(null);
    root.remove("gs-grid", "gs-system");
    if (box) {
      box.remove();
      foot.remove();
      box = null;
    }
    seen = {};
    packs = {};
    drawn = "";
    GS.show(false);
  }
  /* A drawing of ours: one line in a square of 24. */
  function drawing(d) {
    var n = "http://www.w3.org/2000/svg",
      s = document.createElementNS(n, "svg"),
      p = document.createElementNS(n, "path");
    s.setAttribute("viewBox", "0 0 24 24");
    s.setAttribute("aria-hidden", "true");
    p.setAttribute("d", d);
    s.append(p);
    return s;
  }
  function gear() {
    var b = el("gs-tile gs-gear desktop-card-surface text-surface-0"),
      i = el("gs-icon", "", [
        drawing(
          "M4 7h9m5 0h2M4 17h2m5 0h9M13 7a2.5 2.5 0 1 0 5 0a2.5 2.5 0 1 0-5 0M6 17a2.5 2.5 0 1 0 5 0a2.5 2.5 0 1 0-5 0",
        ),
      ]);
    b.append(i, Object.assign(document.createElement("span"), { textContent: "Home screen" }));
    b.tabIndex = 0;
    b.setAttribute("role", "button");
    b.setAttribute("aria-label", "Home screen settings");
    b.addEventListener("click", function () {
      GS.open();
    });
    b.addEventListener("keydown", function (k) {
      if (k.key === "Enter" || k.key === " ") {
        k.preventDefault();
        GS.open();
      }
    });
    return b;
  }
  function tick() {
    if (document.hidden) {
      return;
    }
    /* The clock here was set back: all that was counted from it begins anew, or the old figures would stay. */
    if (Date.now() < beat) {
      asked = refused.at = 0;
      first = first && Date.now();
      came = Date.now() - 25000;
    }
    beat = Date.now();
    ask();
    var grid = document.querySelector(".min-h-100vh>.relative>.py-4>.grid"),
      home = grid && grid.closest(".min-h-100vh");
    if (!home) {
      /* The sign-in page or another screen of ZimaOS: the word lies over the whole page, and is not for them. */
      hush();
      return;
    }
    if (!first) {
      first = Date.now();
      tries = 0;
    }
    if (quick && ((data && box) || Date.now() - first > 5000)) {
      clearInterval(quick);
      quick = 0;
    }
    /* A sign-in of ZimaOS lasts three hours, and its page renews it only when a request of its own is refused; a page that only lies open makes none. Loaded again, it does. Not by our hand: a key to renew with is good for one time only. */
    reload("gs-refused", refused.at && Date.now() - refused.at > 4000 && refused.of.slice(-16));
    /* The service was started with another page: this one is old. Before the drawing, which may not know what the new figures mean. */
    reload("gs-page", data && !grab && data.page !== BUILD && data.page);
    if (failed > 2 || (data ? Date.now() - came > 30000 : Date.now() - first > 5000)) {
      off();
      return;
    }
    /* ZimaOS draws its apps and its clock a moment later, on a slow line seconds later. Before them our cards would stand alone, and jump when they come. */
    if (
      !box &&
      !native(0) &&
      !GS.phone.matches &&
      Date.now() - first < (home.querySelector(".apps-panel-app-card-item") ? 300 : 3000)
    ) {
      return;
    }
    if (!box || box.parentElement !== home || foot.parentElement !== home) {
      if (box) {
        box.remove();
        foot.remove();
      }
      seen = {};
      packs = {};
      drawn = "";
      box = el("gs-box gs-empty");
      foot = el("gs-box", "", [gear()]);
      /* The Tab key: the alarms, the widgets, ZimaOS's own apps, and the tile of the settings last, as they are seen. */
      home.prepend(box);
      home.append(foot);
      root.add("gs-grid");
      empty();
    }
    GS.show(true);
    root.add("gs-grid");
    /* Not under a finger: a tile filled again loses the touch that holds it. */
    if (data && !grab) {
      try {
        show();
        failed = 0;
      } catch (e) {
        /* Three times in a row: ZimaOS's own screen is better than half of ours. */
        failed++;
        console.error("TidyHome could not draw the figures", e);
      }
    }
  }
  /* Back to this tab: the old figures stay for 5 seconds, until the new ones come. */
  document.addEventListener("visibilitychange", function () {
    if (!document.hidden) {
      came = Math.max(came, Date.now() - 25000);
      tick();
    }
  });
  /* Widgets are dragged like the apps: onto another widget they join its block, beside a tile they stand there on their own. A block goes whole by the grip at its top. */
  /* ZimaOS's own dragging (SortableJS) sorts one list, the apps; blocks and places among the apps are not in it. With a finger: press, wait, move. */
  var grab = null,
    spot = null,
    tray = null;
  /* The tray at the bottom: a widget dropped into it leaves the screen and lies there until it is wanted. It opens when a widget is held or dragged. */
  function button(cls, text, go) {
    var b = document.createElement("button");
    b.type = "button";
    b.className = cls;
    b.textContent = text;
    b.addEventListener("click", go);
    return b;
  }
  /* The widgets taken off the screen; one this server has no figures for is not offered. */
  function unused() {
    return GS.now.off.filter(function (x) {
      return GS.absent.indexOf(x) < 0;
    });
  }
  /* The parts of a block that are on the screen now. */
  function live(b) {
    return b.ids.filter(function (id) {
      return (
        id === "clock" ||
        Object.keys(seen).some(function (k) {
          return seen[k].part === id;
        })
      );
    });
  }
  /* A word at the top when a change was not kept. */
  function tell(text) {
    var t = el("gs-told", text);
    t.setAttribute("role", "status");
    (open ? open.e : document.body).append(t);
    setTimeout(function () {
      t.remove();
    }, 5000);
  }
  function lost() {
    tell("Not saved: the server did not take it, so it is as it was.");
  }
  function close() {
    if (tray) {
      tray.remove();
      tray = null;
      root.remove("gs-traying");
    }
  }
  function stock() {
    if (!tray) {
      tray = el("gs-tray");
      tray.setAttribute("role", "region");
      tray.setAttribute("aria-label", "Unused widgets");
      document.body.append(tray);
      root.add("gs-traying");
    }
    tray.classList.remove("gs-over");
    var off = unused(),
      taking = grab && grab.fresh,
      x;
    var text = taking
      ? "Drag it onto the screen"
      : grab
        ? "Drop here to remove"
        : off.length
          ? "Unused widgets: drag one onto the screen or click it"
          : "No unused widgets. Drag one here to remove it.";
    /* A chip under a finger must stay the same element, or the touch is lost. */
    if (taking) {
      tray.firstChild.textContent = text;
      return;
    }
    var focus = tray.contains(document.activeElement);
    x = button("gs-shut", "×", close);
    x.setAttribute("aria-label", "Close");
    tray.replaceChildren(
      el("gs-say", text),
      el(
        "gs-chips",
        "",
        off.map(function (id) {
          var b = button("gs-chip", GS.names[id], function () {
            GS.save(GS.flip("off", [id])).catch(lost);
          });
          b.dataset.gsPut = id;
          return b;
        }),
      ),
      x,
    );
    if (focus) {
      (tray.querySelector("button") || x).focus();
    }
  }
  function over(x, y) {
    return !!tray && far(tray.getBoundingClientRect(), x, y) === 0;
  }
  var mark = el("gs-mark");
  function far(r, x, y) {
    return Math.hypot(Math.max(r.left - x, 0, x - r.right), Math.max(r.top - y, 0, y - r.bottom));
  }
  function near(list, x, y, of) {
    var best = null,
      d = Infinity;
    list.forEach(function (i) {
      var r = of(i).getBoundingClientRect(),
        n = r.width ? far(r, x, y) : Infinity;
      if (n < d) {
        d = n;
        best = i;
      }
    });
    return best;
  }
  function cards(all) {
    var out = [];
    all.forEach(function (b) {
      var t = b.ids[0] === "clock" ? native(0) : null,
        k = Object.keys(seen).filter(function (k) {
          return b.ids.indexOf(seen[k].part) >= 0;
        })[0];
      if (!t && k) {
        t = seen[k].e.closest(".gs-pack") || seen[k].e;
      }
      if (t) {
        out.push({ e: t, b: b });
      }
    });
    document.querySelectorAll(".grid>.apps-panel-app-card-item").forEach(function (t) {
      out.push({ e: t, app: [].indexOf.call(t.parentElement.children, t) });
    });
    out.push({ e: foot.querySelector(".gs-gear"), app: 999 });
    return out;
  }
  /* Where it would land: {away} for the tray, {join: a widget, after} or {beside: a card, after}; null: where it is now. */
  function aim(x, y) {
    if (over(x, y)) {
      return grab.clear ? { away: true } : null;
    }
    var all = GS.blocks(),
      c = near(cards(all), x, y, function (i) {
        return i.e;
      }),
      own,
      r,
      t,
      k;
    if (!c) {
      return null;
    }
    r = c.e.getBoundingClientRect();
    own = c.b && c.b.ids.indexOf(grab.ids[0]) >= 0;
    if (own && !grab.fresh && live(c.b).length <= grab.ids.length) {
      return null;
    }
    var fx = (x - r.left) / r.width,
      edge = Math.min(0.25, 24 / r.width);
    if (
      c.b &&
      c.b.ids[0] !== "clock" &&
      grab.ids[0] !== "clock" &&
      fx > edge &&
      fx < 1 - edge &&
      far(r, x, y) === 0
    ) {
      k = near(
        Object.keys(seen).filter(function (k) {
          return c.b.ids.indexOf(seen[k].part) >= 0;
        }),
        x,
        y,
        function (k) {
          return seen[k].e;
        },
      );
      t = seen[k];
      if (grab.ids.indexOf(t.part) >= 0) {
        return null;
      }
      r = t.e.getBoundingClientRect();
      /* The disks are one widget of several tiles: the line stands before the first or after the last. */
      var kin = Object.keys(seen).filter(function (i) {
          return seen[i].part === t.part;
        }),
        after =
          (kin.indexOf(k) + (t.cells > 1 ? (y - r.top) / r.height : (x - r.left) / r.width)) / kin.length >
          0.5;
      return {
        all: all,
        b: c.b,
        join: t.part,
        e: seen[after ? kin[kin.length - 1] : kin[0]].e,
        after: after,
        down: t.cells > 1,
      };
    }
    return { all: all, b: c.b, app: c.app, e: c.e, after: c.app === 999 ? false : fx > 0.5 };
  }
  function point(s) {
    tray.classList.toggle("gs-over", !!(s && s.away));
    if (!s || s.away) {
      mark.remove();
      return;
    }
    var r = s.e.getBoundingClientRect(),
      m = mark.style;
    mark.classList.toggle("gs-into", !!s.join);
    if (s.down) {
      m.left = r.left + 8 + "px";
      m.width = r.width - 16 + "px";
      m.height = "4px";
      m.top = (s.after ? r.bottom - 2 : r.top - 2) + "px";
    } else {
      m.width = "4px";
      m.height = r.height - (s.join ? 24 : 0) + "px";
      m.top = r.top + (s.join ? 12 : 0) + "px";
      m.left = (s.after ? r.right + (s.join ? -2 : 4) : r.left - (s.join ? 2 : 8)) + "px";
    }
    document.body.append(mark);
  }
  function land(s) {
    if (s.away) {
      GS.save(GS.flip("off", grab.ids, true)).catch(lost);
      return;
    }
    var all = s.all,
      mine = grab.ids,
      made,
      i;
    all.forEach(function (b) {
      b.ids = b.ids.filter(function (x) {
        return mine.indexOf(x) < 0;
      });
    });
    if (s.join) {
      i = s.b.ids.indexOf(s.join) + (s.after ? 1 : 0);
      s.b.ids.splice.apply(s.b.ids, [i, 0].concat(mine));
    } else {
      made = { ids: mine, at: s.b ? s.b.at : s.app === 999 ? 999 : s.app + (s.after ? 1 : 0) };
      if (s.b) {
        i = all.indexOf(s.b) + (s.after ? 1 : 0);
      } else {
        for (i = 0; i < all.length && (s.after ? all[i].at < made.at : all[i].at <= made.at); i++) {}
      }
      all.splice(i, 0, made);
    }
    GS.arrange(
      all.filter(function (b) {
        return b.ids.length;
      }),
      grab.fresh && GS.flip("off", mine),
    ).catch(lost);
  }
  function lift() {
    if (!ready()) {
      drop(false);
      return;
    }
    var r = grab.e.getBoundingClientRect(),
      c = grab.e.cloneNode(true);
    clearTimeout(grab.wait);
    grab.on = true;
    root.remove("gs-system");
    root.add("gs-drag");
    c.classList.add("gs-ghost", "desktop-card-surface", "text-surface-0");
    c.style.cssText +=
      ";width:" + r.width + "px;height:" + r.height + "px;left:" + r.left + "px;top:" + r.top + "px";
    c.style.gridArea = "auto";
    grab.tip = el("gs-tip");
    c.append(grab.tip);
    document.body.append(c);
    grab.ghost = c;
    /* Taken out of a block: what is left there stays one card. */
    grab.out =
      !grab.whole &&
      GS.blocks().some(function (b) {
        return b.ids.indexOf(grab.ids[0]) >= 0 && live(b).length > 1;
      });
    grab.from = grab.whole
      ? [grab.e]
      : Object.keys(seen)
          .filter(function (k) {
            return grab.ids.indexOf(seen[k].part) >= 0;
          })
          .map(function (k) {
            return seen[k].e;
          });
    if (grab.fresh || grab.ids[0] === "clock") {
      grab.from = [grab.e];
    }
    grab.from.forEach(function (e) {
      e.classList.add("gs-lifted");
    });
    stock();
    grab.roll = setInterval(function () {
      var low = tray ? tray.getBoundingClientRect().top : innerHeight,
        d = grab.y < 70 ? -14 : grab.y > low - 50 && grab.y < low ? 14 : 0;
      if (d) {
        scrollBy(0, d);
        follow();
      }
    }, 30);
  }
  function follow() {
    if (!grab || !grab.on) {
      return;
    }
    grab.ghost.style.transform = "translate(" + (grab.x - grab.x0) + "px," + (grab.y - grab.y0) + "px)";
    /* Held in place it lands nowhere; and the tray may open right under it: it counts once the pointer has been outside. */
    if (!grab.fresh && !over(grab.x, grab.y)) {
      grab.clear = true;
    }
    spot = grab.moved ? aim(grab.x, grab.y) : null;
    point(spot);
    var same = spot && spot.join && spot.b.ids.indexOf(grab.ids[0]) >= 0;
    grab.tip.textContent =
      spot && spot.away
        ? "Remove"
        : grab.fresh
          ? spot
            ? spot.join
              ? "Join"
              : "Put here"
            : ""
          : spot
            ? same
              ? "Move here"
              : spot.join
                ? "Join"
                : grab.out
                  ? "Separate"
                  : "Move here"
            : grab.out
              ? "Pull out to separate"
              : "";
  }
  function drop(done, key) {
    if (!grab) {
      return;
    }
    var g = grab,
      s = spot;
    clearTimeout(g.wait);
    clearInterval(g.roll);
    if (g.on) {
      g.ghost.remove();
      mark.remove();
      g.from.forEach(function (e) {
        e.classList.remove("gs-lifted");
      });
      root.remove("gs-drag");
      if (done && s) {
        land(s);
      }
      /* The click that ends the drag is not a click on the tile. */
      var hush = function (e) {
        e.stopPropagation();
        e.preventDefault();
      };
      var end = function () {
        setTimeout(function () {
          document.removeEventListener("click", hush, true);
        }, 50);
      };
      document.addEventListener("click", hush, true);
      /* Cancelled by Escape, the button is still down: the click comes when it is let go. */
      if (key) {
        document.addEventListener("pointerup", end, { once: true });
      } else {
        end();
      }
    }
    grab = null;
    spot = null;
    /* It stays open after a hold without a move, after a removal, and while there is more to take. */
    if (g.on) {
      if (g.fresh ? unused().length : done && (!g.moved || (s && s.away))) {
        stock();
      } else {
        close();
      }
    }
  }
  document.addEventListener("pointerdown", function (e) {
    if (grab || !box || !data || e.button || e.ctrlKey || !e.isPrimary || !root.contains("gs-grid")) {
      return;
    }
    if (
      !e.target.closest("[data-gs-tile],.gs-pack,.gs-chip") &&
      !(native(0) && native(0).contains(e.target))
    ) {
      return;
    }
    var card = e.target.closest(".gs-pack"),
      t = e.target.closest("[data-gs-tile]"),
      n = native(0),
      whole = card && !t,
      chip = e.target.closest(".gs-chip"),
      ids;
    if (chip) {
      ids = [chip.dataset.gsPut];
      t = chip;
    } else if (n && n.contains(e.target)) {
      ids = ["clock"];
      t = n;
    } else if (whole) {
      ids = GS.blocks()
        .filter(function (b) {
          return packs[b.ids[0]] === card;
        })
        .map(function (b) {
          return b.ids;
        })[0];
      t = card;
    } else if (t && seen[t.dataset.gsTile]) {
      ids = [seen[t.dataset.gsTile].part];
    }
    if (!ids) {
      return;
    }
    grab = {
      ids: ids,
      e: t,
      whole: whole,
      fresh: !!chip,
      moved: false,
      x0: e.clientX,
      y0: e.clientY,
      x: e.clientX,
      y: e.clientY,
      id: e.pointerId,
      touch: e.pointerType === "touch",
      on: false,
    };
    if (!chip) {
      grab.wait = setTimeout(
        function () {
          lift();
          follow();
        },
        grab.touch ? 350 : 500,
      );
    }
  });
  document.addEventListener("pointermove", function (e) {
    if (!grab || e.pointerId !== grab.id) {
      return;
    }
    if (e.pointerType === "mouse" && !e.buttons) {
      drop(false);
      return;
    }
    grab.x = e.clientX;
    grab.y = e.clientY;
    grab.moved = grab.moved || Math.hypot(grab.x - grab.x0, grab.y - grab.y0) >= 10;
    if (!grab.on) {
      if (!grab.moved) {
        return;
      }
      if (grab.touch && !grab.fresh) {
        drop(false);
        return;
      }
      lift();
    }
    follow();
  });
  document.addEventListener("pointerup", function (e) {
    if (grab && e.pointerId === grab.id) {
      drop(true);
    }
  });
  document.addEventListener("pointercancel", function () {
    drop(false);
  });
  document.addEventListener("keydown", function (e) {
    if (e.key === "Escape") {
      if (grab) {
        drop(false, true);
      } else {
        close();
      }
    }
  });
  document.addEventListener("click", function (e) {
    if (tray && !tray.contains(e.target) && e.target.isConnected) {
      close();
    }
  });
  document.addEventListener(
    "touchmove",
    function (e) {
      if (grab && grab.on) {
        e.preventDefault();
      }
    },
    { passive: false },
  );
  document.addEventListener("contextmenu", function (e) {
    if (grab && grab.touch) {
      e.preventDefault();
    }
  });
  GS.listen(show);
  GS.listen(function () {
    if (tray && !grab) {
      stock();
    }
  });
  window.addEventListener("resize", show);
  ask();
  quick = setInterval(tick, 50);
  setInterval(tick, 1000);
})();
/* 6. The window with the settings of the screen. */
(function () {
  if (GS.native) {
    return;
  }
  var win = null,
    note = null,
    rows = [],
    saving = 0,
    /* What was not saved, [its name, what is offered for it, whether an open window told it]: told until it is, or the window that told it is shut. */
    refused = {},
    signedOut = false;
  var NAMES = GS.names;
  function el(tag, cls, text, kids) {
    var e = document.createElement(tag);
    if (cls) {
      e.className = cls;
    }
    if (text) {
      e.textContent = text;
    }
    (kids || []).forEach(function (k) {
      if (k) {
        e.append(k);
      }
    });
    return e;
  }
  function tell(text, undo) {
    var all = Object.keys(refused).map(function (x) {
        return refused[x];
      }),
      names = all.map(function (x) {
        return x[0];
      }),
      what = signedOut ? "Your sign-in ran out. Close this window, and the page signs in again." : names[1] ? "Set them again." : "Set it again.",
      here = note.contains(document.activeElement);
    function offer(words, go) {
      var b = el("button", "", words);
      b.type = "button";
      b.addEventListener("click", go);
      return b;
    }
    if (win && win.open && note.isConnected) {
      all.forEach(function (x) {
        x[2] = true;
      });
    }
    note.replaceChildren(text);
    if (undo) {
      note.append(offer("Undo", undo));
    }
    if (names.length) {
      note.append(
        el(
          "span",
          "gs-notsaved",
          "Not saved: " + names.join(", ") + ". " + what,
          all.map(function (x) {
            return x[1] && offer("Undo the reset", x[1]);
          }),
        ),
      );
    }
    /* The button under the focus is gone. Not to "Reset layout": a second Enter would reset it again. */
    if (here) {
      note.focus();
    }
  }
  /* "more": the words after a success (said), what undoes it (undo), what is offered until a refused one is saved (again), bare as in GS.save. */
  function save(key, name, change, more) {
    var n = ++saving,
      m = more || {};
    function end(text, undo) {
      tell(n === saving ? text : "Saving…", n === saving && undo);
    }
    end("Saving…");
    GS.save(change, m.bare).then(
      function () {
        delete refused[key];
        signedOut = false;
        end(m.said || "Saved for every device", m.undo);
      },
      function (e) {
        refused[key] = [name, m.again || (refused[key] || [])[1]];
        signedOut = !!e && e.message === "401";
        end("");
      },
    );
  }
  /* A control that always shows what holds now. */
  function follow(say) {
    rows.push(say);
    say();
  }
  function check(is, label, go) {
    var i = el("input"),
      l = el("label", "gs-check");
    i.type = "checkbox";
    follow(function () {
      i.checked = is();
    });
    i.addEventListener("change", function () {
      go(i.checked);
    });
    l.append(i, el("span", "", label));
    return l;
  }
  /* A box that is empty while something stands on a list of the profile. */
  function shown(key, id, name) {
    return check(
      function () {
        return GS.now[key].indexOf(id) < 0;
      },
      name,
      function (on) {
        save(key + ":" + id, name, GS.flip(key, [id], !on));
      },
    );
  }
  function part(name, kids, hint) {
    return el("section", "", "", [el("h3", "", name)].concat(kids, hint ? [el("p", "", hint)] : []));
  }
  /* A section that the window can be opened at. */
  function section(id, e) {
    e.dataset.gsSection = id;
    e.tabIndex = -1;
    return e;
  }
  function offered(id) {
    return GS.absent.indexOf(id) < 0;
  }
  function layout() {
    var back = el("button", "", "Reset layout"),
      was = null;
    function undo() {
      save("layout", "Layout", was, { again: undo });
    }
    back.type = "button";
    back.addEventListener("click", function () {
      save(
        "layout",
        "Layout",
        function (s) {
          /* For Undo: your own layout, not the usual one of a reset before. */
          if (!was || !GS.usual(s)) {
            was = { order: s.order, join: s.join, at: s.at };
          }
          return { order: null, join: null, at: null };
        },
        { said: "Layout is reset on every device", undo: undo },
      );
    });
    return [
      el(
        "p",
        "",
        "Puts every widget back in its first place, on all your devices. Hidden apps and the city stay as they are.",
      ),
      back,
    ];
  }
  /* Shown while no backup is set up: the widget is not offered then, and nobody would know of it. */
  function backup() {
    var a = el("a", "", "How to set it up");
    a.href = "https://github.com/morgunovtech/tidyhome#optional-backup-limits";
    a.target = "_blank";
    a.rel = "noopener noreferrer";
    return [
      el("p", "", "Your own backup can have a widget. Name two files in the settings on the server:"),
      el("p", "", "BACKUP_STAMP: a file that your script touches after a success."),
      el("p", "", "BACKUP_PROGRESS: a file where it writes the percentage while it runs."),
      el("p", "", "", [a]),
    ];
  }
  function widgets() {
    var ul = el("ul", "gs-two");
    ul.append.apply(
      ul,
      Object.keys(NAMES)
        .filter(offered)
        .map(function (id) {
          return el("li", "", "", [shown("off", id, NAMES[id])]);
        }),
    );
    return [ul];
  }
  function apps() {
    /* A tile is known by its key, a link by its name: it gets another number each time ZimaOS makes it again. */
    return el(
      "ul",
      "gs-two",
      "",
      [].map.call(document.querySelectorAll("[data-app-key]"), function (t) {
        var img = t.querySelector("img"),
          name = (img && img.alt) || t.textContent.trim(),
          raw = t.dataset.appKey,
          key = raw.indexOf("zimaapp://") === 0 && !/\/link\//.test(raw) ? raw.slice(10) : "link:" + name;
        if (t.matches(GS.rule("link:" + name)) && GS.now.hide.indexOf("link:" + name) >= 0) {
          key = "link:" + name;
        }
        return el("li", "", "", [shown("hide", key, name)]);
      }),
    );
  }
  /* Whose choice it was is told by these two sentences of the night service ("read_skips" in src/tidy) and by nothing else. */
  var BY_HOME = "it was left out on the home screen",
    BY_FILE = "UPDATE_SKIP in the settings leaves it out";
  /* A night that is at work or was cut off: its list may still be that of the night before, and nobody can say what it has read. */
  function atWork(t) {
    return t.state === "busy" || t.state === "unknown" || (t.state === "down" && !!t.why);
  }
  /* Why an app is not updated: [the words, "the box is shut: somebody else has left it out"]. "": it is updated. */
  function unmoved(id) {
    var t = GS.tidy || {},
      why = GS.own(t.reasons, id) ? t.reasons[id] : "",
      out = why === BY_HOME || why === BY_FILE,
      back = GS.own(GS.now.unskipped, id) ? GS.now.unskipped[id] : 0,
      next = "Your choice counts from the next night on.",
      is = function (word) {
        return (t[word] || []).indexOf(id) >= 0;
      };
    if (GS.now.skip.indexOf(id) >= 0) {
      return [atWork(t) && !out ? next : "You left it out of the updates."];
    }
    if (why === BY_FILE) {
      return ["UPDATE_SKIP in /etc/tidyhome/settings.conf leaves it out of the updates.", true];
    }
    /* A box that was emptied within a day: no night has surely read it yet. */
    if (back && (atWork(t) ? GS.today() - back < 86400 : why === BY_HOME && t.at < back)) {
      return [next];
    }
    if (why === BY_HOME) {
      return [atWork(t) ? "It was left out of the updates on the home screen." : "Another user left it out of the updates.", true];
    }
    if (is("down")) {
      return ["It did not come back after an update."];
    }
    if (is("stale")) {
      return ["Not updated for days" + (why ? ": " + why : "") + "."];
    }
    return [!is("skipped") ? "" : why ? "Not updated: " + why + "." : "Not updated. The reason is not known."];
  }
  /* The apps and their updates. Only what is left as it is, and why; that there is a new version is told nowhere, for the night brings it. null: an older night service. */
  function updates() {
    var t = GS.tidy,
      names = {};
    if (t === undefined || (t && t.update === undefined)) {
      return null;
    }
    if (t && t.state === "off") {
      return [el("p", "", "Tidy is switched off, so no app is updated. To switch it on: sudo /etc/tidyhome/tidyhome tidy on")];
    }
    if (t && !t.update) {
      return [el("p", "", "Updates are switched off: UPDATE=0 in /etc/tidyhome/settings.conf on the server.")];
    }
    document.querySelectorAll('[data-app-key*="://v2app/"]').forEach(function (e) {
      var id = e.dataset.appKey.split("/").pop(),
        img = e.querySelector("img");
      names[id] = GS.title((img && img.alt) || e.textContent) || id;
    });
    if (t) {
      [].concat(t.skipped || [], t.stale || [], t.down || []).forEach(function (id) {
        if (!GS.own(names, id)) {
          names[id] = id;
        }
      });
    }
    var all = Object.keys(names).map(function (id, i) {
        return [row(id, names[id], "gs-why-" + i), !!unmoved(id)[0]];
      }),
      lists = [true, false].map(function (left) {
        var some = all
          .filter(function (r) {
            return r[1] === left;
          })
          .map(function (r) {
            return r[0];
          });
        /* What a tick means stands above each list: elsewhere in this window it means "on". */
        return some.length ? [el("p", "gs-ask", "Do not update:"), el("ul", left ? "" : "gs-two", "", some)] : [];
      });
    return [
      el(
        "p",
        "",
        (t ? GS.soon() : "What the last night did is not known: the night service had no night yet, or has told nothing for two days.") +
          (t && !GS.soon() ? "" : " ") +
          "At night Tidy keeps your apps up to date, each at most once a week. A new version is tried on a copy of the data first. If the app does not work with it, the former version comes back with its data.",
      ),
      el("p", "", "What you tick here stays as it is, for everybody on this server. What other users tick shows here after the next night."),
    ].concat(lists[0], lists[1]);
  }
  function row(id, name, key) {
    var why = el("p", "gs-reason"),
      title = el("bdi", "", name),
      box = check(
        function () {
          return !!unmoved(id)[1] || GS.now.skip.indexOf(id) >= 0;
        },
        "",
        function (on) {
          var now = GS.today(),
            t = GS.tidy;
          save(
            "skip:" + id,
            "updates of " + name,
            function (s) {
              var back = s.unskipped;
              /* What a night has read since then is of no use any more. */
              Object.keys(back).forEach(function (x) {
                if (x === id ? on : t && back[x] < t.at && !atWork(t)) {
                  delete back[x];
                }
              });
              if (!on) {
                back[id] = now;
              }
              return Object.assign({ unskipped: back }, GS.flip("skip", [id], on)(s));
            },
            { bare: true },
          );
        },
      ),
      input = box.querySelector("input");
    box.querySelector("span").append(title);
    why.id = key;
    input.setAttribute("aria-label", "Do not update " + name);
    input.setAttribute("aria-describedby", key);
    follow(function () {
      var v = unmoved(id);
      why.textContent = v[0];
      input.disabled = !!v[1];
    });
    return el("li", "gs-kept", "", [box, why]);
  }
  function size() {
    return el(
      "div",
      "gs-pick",
      "",
      [
        ["s", "Small"],
        ["m", "Medium"],
        ["l", "Large"],
      ].map(function (x) {
        var i = el("input"),
          l = el("label");
        i.type = "radio";
        i.name = "gs-size";
        follow(function () {
          i.checked = GS.now.size === x[0];
        });
        i.addEventListener("change", function () {
          save("size", "Tile size", { size: x[0] });
        });
        l.append(i, el("span", "", x[1]));
        return l;
      }),
    );
  }
  function city() {
    var now = el("p", "gs-place"),
      find = el("form"),
      field = el("input"),
      go = el("button", "", "Find"),
      none = el("button", "", "No weather"),
      found = el("ul"),
      asked = 0;
    function say() {
      var p = GS.now.place;
      now.textContent = p ? p.name || p.lat + ", " + p.lon : "No weather";
      none.hidden = !p;
    }
    field.type = "search";
    field.placeholder = "City";
    field.setAttribute("aria-label", "City");
    go.type = "submit";
    none.type = "button";
    none.addEventListener("click", function () {
      /* The button goes. By the pointer the focus stays away from the field: a phone would open its keyboard. */
      var keys = none.matches(":focus-visible");
      save("place", "City", { place: null });
      if (keys) {
        field.focus();
      }
    });
    find.append(field, go, none);
    find.addEventListener("submit", function (e) {
      e.preventDefault();
      var q = field.value.trim(),
        n;
      if (q.length < 2) {
        return;
      }
      n = ++asked;
      found.replaceChildren(el("li", "", "Looking…"));
      fetch(
        "https://geocoding-api.open-meteo.com/v1/search?count=5&language=" +
          (/[а-яё]/i.test(q) ? "ru" : "en") +
          "&name=" +
          encodeURIComponent(q),
        { referrerPolicy: "no-referrer" },
      )
        .then(function (r) {
          return r.ok ? r.json() : Promise.reject(new Error(String(r.status)));
        })
        .then(function (d) {
          /* A newer search has begun meanwhile. */
          if (n !== asked) {
            return;
          }
          var r = (d.results || []).map(function (c) {
            var name = [c.name, c.admin1 !== c.name && c.admin1, c.country].filter(Boolean).join(", "),
              b = el("button", "", name);
            b.type = "button";
            b.addEventListener("click", function () {
              save("place", "City", { place: { lat: c.latitude, lon: c.longitude, name: name } });
              found.replaceChildren();
              field.value = "";
            });
            return el("li", "", "", [b]);
          });
          found.replaceChildren.apply(found, r.length ? r : [el("li", "", "Nothing found")]);
        })
        .catch(function () {
          if (n === asked) {
            found.replaceChildren(el("li", "", "The search did not answer. Try again later."));
          }
        });
    });
    /* The key for the stations. It is kept in your profile on this server and goes to IQAir alone. */
    var air = el("form"),
      key = el("input"),
      put = el("button", "", "Save"),
      drop = el("button", "", "Remove key"),
      about = el("p", "gs-place");
    key.type = "password";
    key.autocomplete = "off";
    key.placeholder = "IQAir key";
    key.setAttribute("aria-label", "IQAir key");
    put.type = "submit";
    drop.type = "button";
    drop.addEventListener("click", function () {
      save("air", "Air quality", { air: "" });
    });
    air.append(key, put, drop);
    air.addEventListener("submit", function (e) {
      e.preventDefault();
      var x = key.value.trim();
      if (!/^[\w-]{8,80}$/.test(x)) {
        about.textContent = "This does not look like a key.";
        return;
      }
      save("air", "Air quality", { air: x });
      key.value = "";
    });
    follow(function () {
      var on = !!GS.now.air;
      air.hidden = about.hidden = !GS.now.place;
      key.hidden = put.hidden = on;
      drop.hidden = !on;
      about.textContent = on
        ? GS.refusedKey
          ? "Air: IQAir refused the key, so it is counted by a model."
          : GS.airFrom === "model"
            ? "Air: the stations of IQAir gave no fresh figure, so it is counted by a model. They are asked every half an hour."
            : "Air: from the stations of IQAir."
        : "Air: counted by a model (CAMS, Open-Meteo). With a free key of iqair.com: from stations.";
    });
    follow(say);
    return [now, find, found, about, air];
  }
  function shut() {
    if (win) {
      win.remove();
      win = null;
      rows = [];
      /* The browser tells of the closing late, behind another tab only when it is looked at again: what was refused since then nobody has read. */
      Object.keys(refused).forEach(function (x) {
        if (refused[x][2]) {
          delete refused[x];
        }
      });
    }
  }
  GS.shut = shut;
  function fill() {
    var x = el("button", "gs-close", "×"),
      apart;
    rows = [];
    apart = GS.known && updates();
    x.type = "button";
    x.setAttribute("aria-label", "Close");
    x.addEventListener("click", function () {
      win.close();
    });
    note = el("p", "gs-status");
    note.setAttribute("role", "status");
    note.tabIndex = -1;
    win.replaceChildren(el("header", "", "", [el("h2", "", "Home screen"), x]));
    if (!GS.known) {
      win.append(
        el(
          "p",
          "",
          "Your settings did not load, so they cannot be changed now. Reload the page and try again.",
        ),
      );
      return;
    }
    win.append(
      part(
        "App names",
        [
          check(
            function () {
              return GS.now.names;
            },
            "Show names under the icons",
            function (on) {
              save("names", "App names", { names: on });
            },
          ),
        ],
        "Hidden names appear under the pointer. On a touch screen they always stay.",
      ),
      part("Tile size", [size()]),
      part(
        "Widgets",
        widgets(),
        "Drag widgets on the screen: onto another one to join them in a block, out of the block to separate them. The dots at the top of a block move all of it. While you hold a widget, a tray is open at the bottom: drop it there to remove it, or take an unused one from it. With a finger, press and wait a moment first. " +
          "Without dragging: click a widget, its panel moves, joins, separates and removes it.",
      ),
      part("Weather", city()),
      part(
        "Apps on the screen",
        [apps()],
        "A hidden app keeps working. To change the order of apps, drag them on the screen.",
      ),
      apart ? section("updates", part("App updates", apart)) : "",
      GS.nobackup ? part("Backup", backup()) : "",
      part("Layout", layout()),
      about(),
      note,
    );
    /* Something was refused while the window was shut. */
    tell("");
  }
  /* The version, where the project lives, and the way to ZimaOS's own page. */
  function about() {
    var a = el("a", "", "TidyHome @VERSION@"),
      own = el("a", "", "Open ZimaOS's own page"),
      p = el("p", "gs-about");
    a.href = "https://github.com/morgunovtech/tidyhome";
    a.target = "_blank";
    a.rel = "noopener noreferrer";
    own.href = "/?native";
    p.append(a, " · unofficial, not made by IceWhale · ", own);
    return p;
  }
  /* The choices of another window come with the answer to one's own, what the server says of an app with the figures. */
  GS.news = function () {
    var e = document.activeElement;
    rows.forEach(function (say) {
      say();
    });
    /* A box that is shut loses the focus, and the keyboard would begin at the top of the page. */
    var li = e && e.disabled && e.closest(".gs-window li");
    if (li) {
      li.tabIndex = -1;
      li.focus({ preventScroll: true });
    }
  };
  GS.listen(GS.news);
  /* "at": the section that is wanted; "seen" is called when it is there. */
  GS.open = function (at, seen) {
    if (win) {
      return;
    }
    win = el("dialog", "gs-window");
    win.setAttribute("aria-label", "Home screen");
    win.addEventListener("close", shut);
    win.addEventListener("click", function (e) {
      if (e.target === win) {
        win.close();
      }
    });
    win.append(el("p", "", "Loading…"));
    document.body.append(win);
    win.showModal();
    GS.load()
      .catch(function () {
        GS.known = false;
      })
      .finally(function () {
        if (win) {
          fill();
          var e = at && win.querySelector('[data-gs-section="' + at + '"]');
          if (e) {
            seen();
            e.focus();
            e.scrollIntoView();
          }
        }
      });
  };
})();
