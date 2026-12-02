// Мост между приложением и тем, что есть только в браузере: Телеграм
// и веб-карта (MapLibre + OpenFreeMap, до 14.10.2026 — Яндекс). Приложение зовёт отсюда `window.gorodovye.*`
// (`lib/telegram/telegram_web.dart`, `lib/screens/map/yandex_web_layer.dart`).
//
// Здесь только переходники: решения — что показать, когда слить маркеры,
// куда навести камеру — принимает приложение, как и на телефоне.

(function () {
  'use strict';

  const tg = window.Telegram && window.Telegram.WebApp;
  // Вне Телеграма скрипт Телеграма тоже грузится, но платформа у него
  // `unknown`: так страницу можно открыть в обычном браузере для проверки.
  const inside = !!(tg && tg.platform && tg.platform !== 'unknown');
  const atLeast = (v) => inside && tg.isVersionAtLeast(v);

  if (inside) {
    tg.ready();
    // На весь рост: карта в половину экрана — не карта.
    tg.expand();
    // Иначе жест вниз по карте сворачивает приложение вместо того, чтобы
    // двигать карту.
    if (atLeast('7.7')) tg.disableVerticalSwipes();
    // Шапка и фон Телеграма — цветом приложения (`S.surfaceDefault`),
    // без полосы чужого цвета над картой.
    if (atLeast('6.1')) {
      tg.setHeaderColor('#ffffff');
      tg.setBackgroundColor('#ffffff');
    }
    if (atLeast('7.10')) tg.setBottomBarColor('#ffffff');
  }

  const G = (window.gorodovye = {});

  G.inside = () => inside;

  // ── кнопка «назад» в шапке Телеграма ─────────────────────────────────
  let back = null;
  G.setBack = (visible, onTap) => {
    if (!atLeast('6.1')) return;
    if (back) tg.BackButton.offClick(back);
    back = null;
    if (visible) {
      back = () => onTap();
      tg.BackButton.onClick(back);
      tg.BackButton.show();
    } else {
      tg.BackButton.hide();
    }
  };

  // ── ссылки наружу ────────────────────────────────────────────────────
  // `true` — открыл Телеграм. Ссылки на t.me открываются в самом Телеграме,
  // остальные — во внешнем браузере; приложение при этом не закрывается.
  G.openLink = (url) => {
    if (!inside) return false;
    if (/^https?:\/\/t\.me\//.test(url)) tg.openTelegramLink(url);
    else tg.openLink(url);
    return true;
  };

  // ── облако Телеграма: находки ────────────────────────────────────────
  G.cloudReady = () => atLeast('6.9');
  // Всё облако разом, JSON-объектом. `null` — не прочиталось.
  G.cloudReadAll = () =>
    new Promise((done) => {
      tg.CloudStorage.getKeys((err, keys) => {
        if (err || !keys) return done(null);
        if (!keys.length) return done('{}');
        tg.CloudStorage.getItems(keys, (err2, values) =>
          done(err2 || !values ? null : JSON.stringify(values)));
      });
    });
  G.cloudSet = (key, value) =>
    new Promise((done) =>
      tg.CloudStorage.setItem(key, value, (err, ok) => done(!err && !!ok)));
  G.cloudRemove = (key) =>
    new Promise((done) =>
      tg.CloudStorage.removeItem(key, (err, ok) => done(!err && !!ok)));

  // ── геолокация Телеграма ─────────────────────────────────────────────
  // 'none' — у этого Телеграма её нет (тогда браузерная); 'off' — выключена
  // на устройстве; 'granted' / 'refused' / 'ask' — ответ человека.
  G.locationState = () =>
    new Promise((done) => {
      if (!atLeast('8.0')) return done('none');
      const lm = tg.LocationManager;
      const say = () =>
        done(!lm.isLocationAvailable ? 'off'
          : lm.isAccessGranted ? 'granted'
          : lm.isAccessRequested ? 'refused' : 'ask');
      if (lm.isInited) say(); else lm.init(say);
    });
  // Координаты JSON-ом или `null`. Первый вызов сам спрашивает доступ.
  G.locationGet = () =>
    new Promise((done) =>
      tg.LocationManager.getLocation((d) =>
        done(d ? JSON.stringify({
          lat: d.latitude, lon: d.longitude,
          acc: d.horizontal_accuracy || 50,
        }) : null)));
  G.locationSettings = () => {
    if (atLeast('8.0')) tg.LocationManager.openSettings();
  };

  // ── веб-карта: MapLibre + OpenFreeMap ────────────────────────────────
  // С 14.10.2026 вместо Яндекса (проба, решение автора: «если не понравится —
  // откатим»; откат — этот файл из git и пересборка). Причина: у бесплатного
  // ключа JS API Яндекса 100 запросов в сутки, а при регулярном превышении
  // доступ блокируют без восстановления. OpenFreeMap — данные OpenStreetMap,
  // без ключа и без лимита (https://openfreemap.org/). Подпись источников
  // MapLibre ставит сам.
  //
  // Ключ Яндекса приложение по-прежнему передаёт — здесь он не нужен.
  const LIBRE = 'https://unpkg.com/maplibre-gl@4.7.1/dist/maplibre-gl';
  const STYLE = 'https://tiles.openfreemap.org/styles/liberty';
  // У MapLibre плитка 512 точек, у Яндекса 256: тот же масштаб на единицу
  // меньше. Приложение говорит в масштабах Яндекса — переводим здесь.
  const Z = 1;

  let loading = null;
  G.loadMap = () =>
    (loading ??= new Promise((done) => {
      const css = document.createElement('link');
      css.rel = 'stylesheet';
      css.href = LIBRE + '.css';
      document.head.appendChild(css);
      const s = document.createElement('script');
      s.src = LIBRE + '.js';
      s.onload = () => done(!!window.maplibregl);
      s.onerror = () => done(false);
      document.head.appendChild(s);
    }));

  // Подписи стиля — «латиница + кириллица». Оставляем одну, русскую:
  // name:ru, а нет её — местное name (в Москве оно и так русское).
  const russian = (map) => {
    for (const l of map.getStyle().layers) {
      if (l.type !== 'symbol') continue;
      const tf = map.getLayoutProperty(l.id, 'text-field');
      if (!tf || !JSON.stringify(tf).includes('name')) continue;
      map.setLayoutProperty(l.id, 'text-field',
        ['coalesce', ['get', 'name:ru'], ['get', 'name']]);
    }
  };

  class Map {
    constructor(el, lon, lat, zoom, onMove) {
      this.map = new maplibregl.Map({
        container: el,
        style: STYLE,
        center: [lon, lat],
        zoom: zoom - Z,
        minZoom: 2 - Z,
        maxZoom: 19 - Z,
        attributionControl: { compact: true },
        // Поворот и наклон на телефоне только мешают: карта — плоский план.
        dragRotate: false,
        pitchWithRotate: false,
        touchPitch: false,
      });
      this.map.touchZoomRotate.disableRotation();
      // Холст карты берёт размер элемента в момент создания. Телеграм
      // разворачивает мини-приложение на весь рост уже после — без
      // пересчёта карта рисовалась на верхнюю половину, ниже — пустое поле
      // (телефон автора, 14.10.2026). Яндекс следил за размером сам.
      this.fit = () => this.map.resize();
      this.watch = new ResizeObserver(this.fit);
      this.watch.observe(el);
      if (inside) tg.onEvent('viewportChanged', this.fit);
      this.map.on('style.load', () => russian(this.map));
      this.map.on('move', () => onMove(this.map.getZoom() + Z));
      this.marks = new globalThis.Map();
    }

    // Маркер — готовая картинка [url] размером w×h. Точка карты встаёт
    // в (ax, ay) картинки. Нажимается только квадрат значка (pad от края,
    // сторона side), а не поле под тень вокруг него.
    // transform элемента занят MapLibre — сдвиг на (ax, ay) идёт через offset.
    put(id, lon, lat, url, w, h, ax, ay, pad, side, z, onTap) {
      this.drop(id);
      const el = document.createElement('div');
      el.style.cssText = 'pointer-events:none;' +
        `width:${w}px;height:${h}px;z-index:${z}`;
      const img = document.createElement('img');
      img.src = url;
      img.width = w;
      img.height = h;
      img.draggable = false;
      img.style.cssText = 'display:block;user-select:none;pointer-events:none';
      el.appendChild(img);
      if (onTap) {
        const hit = document.createElement('div');
        hit.style.cssText = 'position:absolute;pointer-events:auto;' +
          `cursor:pointer;left:${pad}px;top:${pad}px;` +
          `width:${side}px;height:${side}px`;
        hit.addEventListener('click', (e) => {
          e.stopPropagation();
          onTap(id);
        });
        el.appendChild(hit);
      }
      const marker = new maplibregl.Marker({
        element: el, anchor: 'top-left', offset: [-ax, -ay],
      }).setLngLat([lon, lat]).addTo(this.map);
      this.marks.set(id, { marker, el });
    }

    show(id, visible) {
      const m = this.marks.get(id);
      if (m) m.el.style.display = visible ? '' : 'none';
    }

    drop(id) {
      const m = this.marks.get(id);
      if (!m) return;
      m.marker.remove();
      this.marks.delete(id);
    }

    move(lon, lat, zoom, ms) {
      const to = { center: [lon, lat], zoom: zoom - Z };
      if (ms > 0) this.map.easeTo({ ...to, duration: ms });
      else this.map.jumpTo(to);
    }

    zoom() { return this.map.getZoom() + Z; }
    lon() { return this.map.getCenter().lng; }
    lat() { return this.map.getCenter().lat; }

    destroy() {
      this.watch.disconnect();
      if (inside) tg.offEvent('viewportChanged', this.fit);
      this.map.remove();
    }
  }

  G.createMap = (el, lon, lat, zoom, onMove) =>
    new Map(el, lon, lat, zoom, onMove);
  // Методы карты отдельными функциями: так их проще звать из приложения.
  G.mapPut = (m, ...a) => m.put(...a);
  G.mapShow = (m, id, v) => m.show(id, v);
  G.mapDrop = (m, id) => m.drop(id);
  G.mapMove = (m, lon, lat, zoom, ms) => m.move(lon, lat, zoom, ms);
  G.mapZoom = (m) => m.zoom();
  G.mapLon = (m) => m.lon();
  G.mapLat = (m) => m.lat();
  G.mapDestroy = (m) => m.destroy();
})();
