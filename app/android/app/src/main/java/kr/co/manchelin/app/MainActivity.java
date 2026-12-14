package kr.co.manchelin.app;

import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.webkit.WebResourceRequest;
import android.webkit.WebView;
import androidx.activity.EdgeToEdge;
import com.getcapacitor.Bridge;
import com.getcapacitor.BridgeActivity;
import com.getcapacitor.BridgeWebViewClient;

/**
 * 맨슐랭 앱.
 * 결제 중 카카오페이·네이버페이·토스·카드사 앱(intent://, kakaotalk:// 등)으로 넘어가는 링크를
 * 앱 밖으로 열어주고, 앱이 없으면 플레이스토어 설치 화면으로 보내요.
 */
public class MainActivity extends BridgeActivity {

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        EdgeToEdge.enable(this);
        Bridge b = getBridge();
        if (b != null) b.setWebViewClient(new PayAwareClient(b));
    }

    private class PayAwareClient extends BridgeWebViewClient {
        PayAwareClient(Bridge bridge) { super(bridge); }

        @Override
        public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
            Uri uri = request.getUrl();
            String scheme = uri.getScheme() == null ? "" : uri.getScheme();
            if (scheme.equals("http") || scheme.equals("https")) return super.shouldOverrideUrlLoading(view, request);
            return openExternal(uri.toString());
        }

        private boolean openExternal(String url) {
            try {
                Intent intent;
                if (url.startsWith("intent:")) {
                    intent = Intent.parseUri(url, Intent.URI_INTENT_SCHEME);
                    intent.addCategory(Intent.CATEGORY_BROWSABLE);
                    intent.setComponent(null);
                    intent.setSelector(null);
                } else {
                    intent = new Intent(Intent.ACTION_VIEW, Uri.parse(url));
                }
                try {
                    startActivity(intent);
                } catch (ActivityNotFoundException e) {
                    // 앱이 없으면: intent의 대체 주소 → 플레이스토어 설치 화면
                    String fallback = intent.getStringExtra("browser_fallback_url");
                    if (fallback != null) {
                        getBridge().getWebView().loadUrl(fallback);
                    } else if (intent.getPackage() != null) {
                        startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=" + intent.getPackage())));
                    }
                }
            } catch (Exception e) {
                // 잘못된 링크는 무시
            }
            return true;
        }
    }
}
