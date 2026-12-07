import Foundation
import WebKit

/// 注入到 OA 门户页面里的移动端适配脚本
enum MobileAdapter {
    static let messageHandlerName = "oaBridge"

    static func makeUserScript() -> WKUserScript {
        WKUserScript(
            source: javaScript,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
    }

    private static let javaScript = #"""
    (function () {
      if (window.__oaMobileReady) { return; }
      window.__oaMobileReady = true;

      function post(payload) {
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.oaBridge) {
            window.webkit.messageHandlers.oaBridge.postMessage(payload);
          }
        } catch (e) {}
      }

      var css = `
        html, body { -webkit-text-size-adjust: 100% !important; }
        body { -webkit-tap-highlight-color: transparent; }
        .main-header > .navbar { min-height: 50px !important; }
        .main-header .logo-div { height: 50px !important; display: flex; align-items: center; padding-left: 44px; }
        .main-header .logo-div img { height: 26px !important; max-width: 42vw; object-fit: contain; }
        .top-menu-all .top-menu-item { padding: 12px 10px !important; font-size: 13px !important; }
        .top-menu-all .top-menu-more { margin-top: 4px !important; }
        .navbar-custom-menu { max-width: 45vw; overflow-x: auto; overflow-y: hidden; white-space: nowrap; }
        .navbar-custom-menu > ul { display: flex; flex-wrap: nowrap; }
        .main-sidebar, .left-side { padding-top: 50px !important; width: 218px !important; }
        .main-sidebar { position: fixed; z-index: 2050; transform: translateX(-100%); transition: transform .22s ease; }
        body.oa-drawer-open .main-sidebar { transform: translateX(0); box-shadow: 2px 0 14px rgba(0,0,0,.28); }
        #oa-drawer-mask { position: fixed; z-index: 2040; top: 0; left: 0; right: 0; bottom: 0; background: rgba(0,0,0,.35); display: none; }
        body.oa-drawer-open #oa-drawer-mask { display: block; }
        #nav-cnt { overflow-x: auto !important; overflow-y: hidden !important; -webkit-overflow-scrolling: touch; }
        #nav-tabs-main, #nav-tabs { display: flex !important; flex-wrap: nowrap !important; }
        #nav-tabs-main > li, #nav-tabs > li { flex: 0 0 auto !important; font-size: 12px !important; }
        #tab-content { top: 36px !important; }
        .tab-more { display: none !important; }
        .layer-anim, .layui-layer { max-width: 96vw !important; }
        .layui-layer-page .layui-layer-content { max-width: 96vw !important; }
        table { max-width: 100%; }
        .box, .content-wrapper { padding: 6px !important; }
      `;

      var style = document.createElement('style');
      style.type = 'text/css';
      style.appendChild(document.createTextNode(css));
      (document.head || document.documentElement).appendChild(style);

      // 允许双指缩放
      var meta = document.querySelector('meta[name="viewport"]');
      if (meta) {
        meta.setAttribute('content', 'width=device-width, initial-scale=1, maximum-scale=3, user-scalable=yes');
      }

      // 抽屉菜单按钮
      var header = document.querySelector('.main-header .navbar');
      if (header && !document.getElementById('oa-drawer-btn')) {
        var button = document.createElement('a');
        button.id = 'oa-drawer-btn';
        button.setAttribute('href', 'javascript:void(0);');
        button.innerHTML = '<i class="fa fa-bars" aria-hidden="true"></i>';
        button.style.cssText = 'position:absolute;left:8px;top:14px;z-index:2100;color:#3c8dbc;font-size:19px;padding:4px 8px;';
        button.addEventListener('click', function (event) {
          event.preventDefault();
          event.stopPropagation();
          document.body.classList.toggle('oa-drawer-open');
        });
        header.appendChild(button);

        var mask = document.createElement('div');
        mask.id = 'oa-drawer-mask';
        mask.addEventListener('click', function () {
          document.body.classList.remove('oa-drawer-open');
        });
        document.body.appendChild(mask);
      }

      document.addEventListener('click', function (event) {
        var target = event.target;
        if (target && target.closest && target.closest('#leftMenu a')) {
          document.body.classList.remove('oa-drawer-open');
        }
      }, true);

      // iframe 内部页面做一点紧凑化处理
      function styleFrame(frame) {
        try {
          var doc = frame.contentDocument || (frame.contentWindow && frame.contentWindow.document);
          if (!doc || !doc.documentElement || frame.__oaStyled) { return; }
          frame.__oaStyled = true;
          var innerStyle = doc.createElement('style');
          innerStyle.appendChild(doc.createTextNode(
            'html{-webkit-text-size-adjust:100% !important}' +
            'body{padding:4px !important;font-size:13px}' +
            'table{font-size:12px !important}' +
            'input,select,textarea,button{font-size:13px !important;max-width:100%}'
          ));
          (doc.head || doc.documentElement).appendChild(innerStyle);
        } catch (e) {}
      }

      function scanFrames() {
        var frames = document.querySelectorAll('#tab-content iframe');
        for (var i = 0; i < frames.length; i++) { styleFrame(frames[i]); }
      }
      scanFrames();
      setInterval(scanFrames, 1200);

      // 未读数字上报（顶部 badge / 标题里的数字）
      var lastBadge = -1;
      function reportBadge() {
        var total = 0;
        var badges = document.querySelectorAll('.main-header .badge, .main-header .label-danger, #nav-tabs .badge');
        for (var i = 0; i < badges.length; i++) {
          var value = parseInt((badges[i].textContent || '').replace(/[^0-9]/g, ''), 10);
          if (!isNaN(value)) { total += value; }
        }
        if (total !== lastBadge) {
          lastBadge = total;
          post({ type: 'badge', count: total });
        }
        var title = document.title || '';
        post({ type: 'title', title: title });
      }
      reportBadge();
      setInterval(reportBadge, 4000);

      post({ type: 'ready', url: location.href });
    })();
    """#
}
