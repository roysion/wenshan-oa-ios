import Foundation
import WebKit

/// 注入到 OA 门户里的桥接脚本。
/// 职责：隐藏 OA 自带的 PC 端外壳（顶栏/侧边栏/标签栏）、把全部功能菜单与标签状态交给原生、
/// 让 iframe 内页在窄屏上可用（仪表盘重排成单列，老式 JSP 页面按桌面宽度缩放后整体适配）。
/// 这段脚本已在 393x852 的真实尺寸下对着线上 OA 验证过。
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
      if (window.__oaNativeReady) { return; }
      window.__oaNativeReady = true;

      function post(payload) {
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.oaBridge) {
            window.webkit.messageHandlers.oaBridge.postMessage(payload);
          }
        } catch (e) {}
      }

      var css = `
        /* 隐藏 OA 自带的顶栏、侧边栏、标签栏，交给原生 App 渲染 */
        .main-header, .main-sidebar, .left-side, #nav-cnt, .tab-more,
        #marsk_top, #marsk_top_01, .jsjsy_mes { display: none !important; }
        html, body { overflow: hidden !important; -webkit-text-size-adjust: 100% !important; }
        #sec01 {
          position: fixed !important; top: 0 !important; left: 0 !important;
          right: 0 !important; bottom: 0 !important; height: auto !important;
          width: auto !important; padding: 0 !important; margin: 0 !important; display: block !important;
        }
        #tab-content {
          position: absolute !important; top: 0 !important; left: 0 !important;
          right: 0 !important; bottom: 0 !important; height: auto !important;
        }
        #tab-content .tab-pane, #tab-content iframe { width: 100% !important; height: 100% !important; }
        #tab-content iframe { border: 0 !important; }
      `;
      var style = document.createElement('style');
      style.type = 'text/css';
      style.appendChild(document.createTextNode(css));
      (document.head || document.documentElement).appendChild(style);

      var meta = document.querySelector('meta[name="viewport"]');
      if (meta) { meta.setAttribute('content', 'width=device-width, initial-scale=1'); }

      // ---------- 供原生调用 ----------
      window.__oaNative = {
        menus: function () {
          var result = [];
          var root = window.funTreeStr;
          if (!root || !root.childNodes) { return JSON.stringify(result); }
          var push = function (top, group, leaf) {
            result.push({
              id: leaf.id || '',
              name: (leaf.name || '').trim(),
              top: top,
              group: group,
              icon: leaf.ic_class || '',
              url: leaf.url || '',
              activity: leaf.activity || ''
            });
          };
          root.childNodes.forEach(function (top) {
            (top.childNodes || []).forEach(function (group) {
              if (group.childNodes && group.childNodes.length) {
                group.childNodes.forEach(function (leaf) { if (leaf.url) { push(top.name, group.name, leaf); } });
              } else if (group.url) {
                push(top.name, '', group);
              }
            });
          });
          return JSON.stringify(result);
        },
        findMenu: function (id) {
          var root = window.funTreeStr;
          if (!root || !root.childNodes) { return null; }
          var found = null;
          var visit = function (node) {
            if (found) { return; }
            if (node.url && node.id === id) { found = node; return; }
            (node.childNodes || []).forEach(visit);
          };
          visit(root);
          return found;
        },
        openMenu: function (id) {
          var el = document.querySelector('#leftMenu a[fun_id="' + id + '"]');
          if (el && typeof window.openFun === 'function') {
            window.openFun(el);
            return true;
          }
          var node = window.__oaNative.findMenu(id);
          if (!node) { return false; }
          var url = node.url;
          if (node.activity) {
            url += (url.indexOf('?') > -1 ? '&' : '?') + 'activity=' + node.activity;
          }
          if (window.index && typeof window.index.openWindow === 'function') {
            window.index.openWindow(node.id, node.name, url, node.ic_class, true);
            return true;
          }
          return false;
        },
        tabs: function () {
          var list = [];
          var nodes = document.querySelectorAll('#nav-tabs-main > li, #nav-tabs > li');
          for (var i = 0; i < nodes.length; i++) {
            var li = nodes[i];
            var label = li.getAttribute('title');
            if (!label) { var a = li.querySelector('lable, label, a'); label = a ? (a.textContent || '').trim() : ''; }
            list.push({
              id: li.id || '',
              title: (label || '').trim(),
              active: li.className.indexOf('active') > -1,
              closable: li.getAttribute('closable') === 'true'
            });
          }
          return JSON.stringify(list);
        },
        showTab: function (id) {
          try { as.tabs.show(id); return true; } catch (e) { return false; }
        },
        closeTab: function (id) {
          try { as.tabs.close(id); return true; } catch (e) { return false; }
        },
        currentTitle: function () {
          var li = document.querySelector('#nav-tabs > li.active, #nav-tabs-main > li.active');
          if (li) { return (li.getAttribute('title') || li.textContent || '').trim(); }
          return document.title || '';
        },
        openPersonalSetting: function () {
          var el = document.getElementById('personalSetting');
          if (el) { el.click(); return true; }
          return false;
        }
      };

      // ---------- iframe 自适应宽度 ----------
      var MIN_SCALE = 0.5;

      function injectStyle(doc, css) {
        if (doc.querySelector('style[data-oa-fit]')) { return; }
        var inner = doc.createElement('style');
        inner.setAttribute('data-oa-fit', '1');
        inner.appendChild(doc.createTextNode(css));
        (doc.head || doc.documentElement).appendChild(inner);
      }

      function injectDashboardCSS(doc) {
        injectStyle(doc,
          'html{-webkit-text-size-adjust:100% !important}' +
          'body{overflow-x:hidden !important}' +
          'input,select,textarea,button{max-width:100% !important}' +
          '.protal-div{display:block !important;width:100% !important;max-width:100% !important}' +
          '.pflex{flex-wrap:wrap !important;max-width:100% !important}' +
          '.protal-module,.protal-module.half,.protal-module.half.left,.protal-module.half.right{' +
          'position:static !important;float:none !important;display:block !important;' +
          'flex:1 1 100% !important;width:100% !important;max-width:100% !important;' +
          'margin:0 0 10px 0 !important;box-sizing:border-box !important}' +
          '.protal-title .title-right{width:auto !important;max-width:100% !important;overflow-x:auto !important}' +
          '.protal-module{height:auto !important;min-height:40px !important}' +
          '.col-md-1,.col-md-2,.col-md-3,.col-md-4,.col-md-5,.col-md-6,.col-md-7,.col-md-8,.col-md-9,.col-md-10,.col-md-11,.col-md-12,' +
          '.col-lg-1,.col-lg-2,.col-lg-3,.col-lg-4,.col-lg-5,.col-lg-6,.col-lg-7,.col-lg-8,.col-lg-9,.col-lg-10,.col-lg-11,.col-lg-12{' +
          'float:none !important;width:100% !important;max-width:100% !important}'
        );
      }

      function injectFormCSS(doc) {
        injectStyle(doc,
          'html{-webkit-text-size-adjust:100% !important}' +
          'input,select,textarea,button{max-width:100% !important}' +
          'td,th,label{white-space:nowrap !important}' +
          '.datagrid-view,.datagrid-body{overflow-x:auto !important;-webkit-overflow-scrolling:touch}' +
          'body{overflow-x:hidden !important}'
        );
      }

      /// 把「文件标题：」这类短标签改成不换行，避免被逐字竖排
      function fixShortLabels(doc) {
        if (doc.__oaLabelsFixed) { return; }
        doc.__oaLabelsFixed = true;
        var nodes = doc.querySelectorAll('td, th, span, label, div');
        for (var i = 0; i < nodes.length && i < 4000; i++) {
          var el = nodes[i];
          if (el.children.length > 0) { continue; }
          var text = (el.textContent || '').trim();
          if (text.length > 0 && text.length <= 12 && /[：:]$/.test(text)) {
            el.style.whiteSpace = 'nowrap';
          }
        }
      }

      function measure(doc) {
        return Math.max(doc.documentElement.scrollWidth, doc.body.scrollWidth, 1);
      }

      function fitFrame(frame) {
        try {
          var doc = frame.contentDocument || (frame.contentWindow && frame.contentWindow.document);
          if (!doc || !doc.body) { return; }
          var available = frame.clientWidth || document.documentElement.clientWidth;
          if (available < 50) { return; }

          var isDashboard = !!doc.querySelector('.protal-div');
          if (isDashboard) {
            injectDashboardCSS(doc);
            var filterModule = doc.querySelector('.protal-div > .protal-module');
            if (filterModule && filterModule.querySelector('select') && !filterModule.__oaHidden) {
              filterModule.__oaHidden = true;
              filterModule.style.display = 'none';
            }
          } else {
            injectFormCSS(doc);
            fixShortLabels(doc);
            // 老 JSP 页面是桌面固定宽度：先撑到 720px 再整体缩放，避免右侧被截断
            if (!doc.body.__oaMinWidth) {
              doc.body.__oaMinWidth = true;
              doc.body.style.minWidth = '720px';
            }
          }

          doc.documentElement.style.zoom = '';
          doc.body.style.zoom = '';
          doc.body.style.width = '100%';

          var contentWidth = measure(doc);
          var scale = Math.min(1, Math.max(MIN_SCALE, available / contentWidth));
          if (contentWidth <= available + 2) { return; }

          for (var i = 0; i < 2; i++) {
            doc.body.style.zoom = String(scale);
            doc.body.style.width = Math.ceil(100 / scale) + '%';
            var after = measure(doc);
            if (after <= available + 2) { break; }
            scale = Math.max(MIN_SCALE, scale * (available / after));
          }
        } catch (e) {}
      }
      function scanFrames() {
        var frames = document.querySelectorAll('#tab-content iframe');
        for (var i = 0; i < frames.length; i++) {
          var f = frames[i];
          if (f.__oaFitDone && f.clientWidth === f.__oaFitWidth) { continue; }
          f.__oaFitDone = true;
          f.__oaFitWidth = f.clientWidth;
          fitFrame(f);
        }
      }
      scanFrames();
      setInterval(scanFrames, 1500);
      window.addEventListener('resize', scanFrames);

      // ---------- 状态上报 ----------
      var lastTabs = '';
      function reportTabs() {
        var json = window.__oaNative.tabs();
        if (json !== lastTabs) {
          lastTabs = json;
          post({ type: 'tabs', payload: json });
        }
        post({ type: 'title', title: window.__oaNative.currentTitle() });
      }
      reportTabs();
      setInterval(reportTabs, 1200);

      var observer = new MutationObserver(function () { reportTabs(); });
      var navMain = document.getElementById('nav-tabs-main');
      var navTabs = document.getElementById('nav-tabs');
      if (navMain) { observer.observe(navMain, { childList: true, subtree: true, attributes: true }); }
      if (navTabs) { observer.observe(navTabs, { childList: true, subtree: true, attributes: true }); }

      var lastBadge = -1;
      function reportBadge() {
        var total = 0;
        var badges = document.querySelectorAll('.badge, .label-danger');
        for (var i = 0; i < badges.length; i++) {
          var v = parseInt((badges[i].textContent || '').replace(/[^0-9]/g, ''), 10);
          if (!isNaN(v)) { total += v; }
        }
        if (total !== lastBadge) { lastBadge = total; post({ type: 'badge', count: total }); }
      }
      reportBadge();
      setInterval(reportBadge, 5000);

      var nameNode = document.getElementById('personName');
      post({ type: 'user', name: nameNode ? (nameNode.textContent || '').trim() : '' });
      post({ type: 'ready', url: location.href });
      post({ type: 'menus', payload: window.__oaNative.menus() });
    })();
    """#
}
