import Foundation
import WebKit

/// 注入到 OA 门户页面里的移动端适配脚本。
/// 这段 JS 已在真机尺寸（393x852）的浏览器里对着线上的文山 OA 调过版。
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

        /* 顶栏压缩到 88px：44 品牌行 + 44 菜单行 */
        .main-header { height: 88px !important; max-height: 88px !important; overflow: hidden !important; }
        .main-header > .navbar { min-height: 88px !important; height: 88px !important; padding: 0 !important; margin: 0 !important; }
        .logo-div { position: absolute !important; top: 0 !important; left: 0 !important; height: 44px !important; width: auto !important; display: flex !important; align-items: center !important; padding-left: 44px !important; }
        .logo-div img { height: 24px !important; max-width: 52vw !important; object-fit: contain !important; }
        .top-menu-all { position: absolute !important; top: 44px !important; left: 0 !important; right: 0 !important; width: auto !important; height: 44px !important; }
        #topMenu { height: 44px !important; overflow-x: auto !important; overflow-y: hidden !important; white-space: nowrap !important; -webkit-overflow-scrolling: touch !important; max-width: 74vw !important; }
        .top-menu-all .top-menu-item { display: inline-block !important; padding: 0 12px !important; height: 44px !important; line-height: 44px !important; font-size: 14px !important; }
        .top-menu-all .top-menu-more { margin-top: 0 !important; height: 44px !important; line-height: 44px !important; }
        .navbar-custom-menu { position: absolute !important; top: 0 !important; right: 0 !important; max-width: 52vw !important; }
        .navbar-custom-menu > ul { display: flex !important; flex-wrap: nowrap !important; height: 44px !important; align-items: center !important; }
        .navbar-custom-menu > ul > li > a { padding: 8px 10px !important; line-height: 28px !important; }

        /* 侧边栏改抽屉 */
        .main-sidebar, .left-side { padding-top: 88px !important; width: 220px !important; }
        .main-sidebar { position: fixed !important; top: 0 !important; z-index: 2050 !important; transform: translateX(-100%); transition: transform .22s ease; }
        body.oa-drawer-open .main-sidebar { transform: translateX(0) !important; box-shadow: 2px 0 14px rgba(0,0,0,.28); }
        #oa-drawer-mask { position: fixed; z-index: 2040; top: 0; left: 0; right: 0; bottom: 0; background: rgba(0,0,0,.35); display: none; }
        body.oa-drawer-open #oa-drawer-mask { display: block; }

        /* 主区域与标签栏 */
        #sec01 { height: calc(100vh - 88px) !important; padding: 0 !important; }
        #nav-cnt { height: 34px !important; overflow-x: auto !important; overflow-y: hidden !important; -webkit-overflow-scrolling: touch !important; }
        #nav-tabs-main, #nav-tabs { height: 34px !important; display: flex !important; flex-wrap: nowrap !important; }
        #nav-tabs-main > li, #nav-tabs > li { flex: 0 0 auto !important; height: 34px !important; }
        #nav-tabs-main > li > a, #nav-tabs > li > a, #nav-tabs li .tab-title { padding: 0 10px !important; line-height: 34px !important; font-size: 12px !important; height: 34px !important; }
        #tab-content { top: 34px !important; }
        .tab-more { display: none !important; }

        /* 栅格在窄屏上改为单列（Bootstrap 的 md/lg 列） */
        .col-md-1, .col-md-2, .col-md-3, .col-md-4, .col-md-5, .col-md-6,
        .col-md-7, .col-md-8, .col-md-9, .col-md-10, .col-md-11, .col-md-12,
        .col-lg-1, .col-lg-2, .col-lg-3, .col-lg-4, .col-lg-5, .col-lg-6,
        .col-lg-7, .col-lg-8, .col-lg-9, .col-lg-10, .col-lg-11, .col-lg-12 {
          float: none !important; width: 100% !important;
        }

        /* 弹层自适应 */
        .layui-layer, .layui-layer-page { max-width: 96vw !important; left: 2vw !important; }
        .layui-layer-content { max-width: 94vw !important; }
        .box, .content-wrapper { padding: 4px !important; }
      `;

      var style = document.createElement('style');
      style.type = 'text/css';
      style.appendChild(document.createTextNode(css));
      (document.head || document.documentElement).appendChild(style);

      var meta = document.querySelector('meta[name="viewport"]');
      if (meta) {
        meta.setAttribute('content', 'width=device-width, initial-scale=1, maximum-scale=3, user-scalable=yes');
      }

      // 抽屉按钮（左上角）
      var header = document.querySelector('.main-header .navbar');
      if (header && !document.getElementById('oa-drawer-btn')) {
        var button = document.createElement('a');
        button.id = 'oa-drawer-btn';
        button.setAttribute('href', 'javascript:void(0);');
        button.innerHTML = '<i class="fa fa-bars" aria-hidden="true"></i>';
        button.style.cssText = 'position:fixed;left:6px;top:8px;z-index:2100;color:#fff;font-size:18px;padding:6px 8px;';
        button.addEventListener('click', function (event) {
          event.preventDefault();
          event.stopPropagation();
          document.body.classList.toggle('oa-drawer-open');
        });
        header.appendChild(button);

        var mask = document.createElement('div');
        mask.id = 'oa-drawer-mask';
        mask.addEventListener('click', function () { document.body.classList.remove('oa-drawer-open'); });
        document.body.appendChild(mask);
      }

      document.addEventListener('click', function (event) {
        var target = event.target;
        if (target && target.closest && target.closest('#leftMenu a')) {
          document.body.classList.remove('oa-drawer-open');
        }
      }, true);

      // iframe 内页：整体缩放，让桌面宽度的表格塞进手机屏
      var FRAME_ZOOM = 0.72;
      function styleFrame(frame) {
        try {
          var doc = frame.contentDocument || (frame.contentWindow && frame.contentWindow.document);
          if (!doc || !doc.documentElement || frame.__oaStyled) { return; }
          if (!doc.body) { return; }
          frame.__oaStyled = true;
          var innerStyle = doc.createElement('style');
          innerStyle.appendChild(doc.createTextNode(
            'html{-webkit-text-size-adjust:100% !important}' +
            'body{zoom:' + FRAME_ZOOM + ';width:' + (100 / FRAME_ZOOM) + '% !important;padding:2px !important}' +
            '.col-md-1,.col-md-2,.col-md-3,.col-md-4,.col-md-5,.col-md-6,.col-md-7,.col-md-8,.col-md-9,.col-md-10,.col-md-11,.col-md-12,' +
            '.col-lg-1,.col-lg-2,.col-lg-3,.col-lg-4,.col-lg-5,.col-lg-6,.col-lg-7,.col-lg-8,.col-lg-9,.col-lg-10,.col-lg-11,.col-lg-12{float:none !important;width:100% !important}' +
            'table{font-size:13px !important}' +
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

      // 通知门户重新计算高度（我们改了顶栏高度）
      try {
        window.dispatchEvent(new Event('resize'));
        if (window.jQuery) { window.jQuery(window).trigger('resize'); }
      } catch (e) {}

      var lastBadge = -1;
      function reportBadge() {
        var total = 0;
        var badges = document.querySelectorAll('.main-header .badge, .main-header .label-danger, #nav-tabs .badge');
        for (var i = 0; i < badges.length; i++) {
          var value = parseInt((badges[i].textContent || '').replace(/[^0-9]/g, ''), 10);
          if (!isNaN(value)) { total += value; }
        }
        if (total !== lastBadge) { lastBadge = total; post({ type: 'badge', count: total }); }
        post({ type: 'title', title: document.title || '' });
      }
      reportBadge();
      setInterval(reportBadge, 4000);

      post({ type: 'ready', url: location.href });
    })();
    """#
}
