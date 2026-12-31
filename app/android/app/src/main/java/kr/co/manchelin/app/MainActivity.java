package kr.co.manchelin.app;

import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.Settings;
import android.webkit.WebResourceRequest;
import android.webkit.WebView;
import android.widget.Toast;
import androidx.activity.EdgeToEdge;
import com.getcapacitor.Bridge;
import com.getcapacitor.BridgeActivity;
import com.getcapacitor.BridgeWebViewClient;

/**
 * 맨슐랭 앱.
 * 결제 중 카카오페이·네이버페이·토스·카드사 앱으로 넘어가는 링크(intent://, kakaotalk:// 등)를 앱 밖으로 열어주고,
 * 앱이 없으면 플레이스토어 설치 화면으로 보내요.
 */
public class MainActivity extends BridgeActivity {

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        EdgeToEdge.enable(this);
        Bridge b = getBridge();
        if (b != null) {
            b.setWebViewClient(new PayAwareClient(b));
            // 휴대폰 글자 크기를 따라 앱 글자도 커지되, 150%까지만 (200%에선 화면 글자가 서로 겹쳐요).
            // 더 크게 보고 싶은 분은 앱 설정의 '큰 글씨'를 함께 켜면 화면 전체가 같이 커져요.
            android.webkit.WebSettings ws = b.getWebView().getSettings();
            if (ws.getTextZoom() > 150) ws.setTextZoom(150);
        }
    }

    private void toast(String msg) {
        runOnUiThread(() -> Toast.makeText(this, msg, Toast.LENGTH_SHORT).show());
    }

    /** http(s)가 아닌 결제 앱 링크를 열어요. 처리했으면 true. */
    boolean openPaymentLink(String url) {
        if (url == null) return false;
        Uri uri = Uri.parse(url);
        String scheme = uri.getScheme() == null ? "" : uri.getScheme().toLowerCase();
        if (scheme.equals("http") || scheme.equals("https") || scheme.equals("about") || scheme.equals("javascript") || scheme.equals("data") || scheme.equals("blob")) return false;
        Intent intent;
        try {
            if (scheme.equals("intent")) {
                intent = Intent.parseUri(url, Intent.URI_INTENT_SCHEME);
                intent.addCategory(Intent.CATEGORY_BROWSABLE);
                intent.setComponent(null);
                intent.setSelector(null);
            } else {
                intent = new Intent(Intent.ACTION_VIEW, uri);
            }
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        } catch (Exception e) {
            toast("결제 앱 링크를 열 수 없어요");
            return true;
        }
        try {
            startActivity(intent);
        } catch (ActivityNotFoundException e) {
            String pkg = intent.getPackage();
            if (pkg == null && scheme.equals("kakaotalk")) pkg = "com.kakao.talk";
            if (pkg == null && scheme.equals("supertoss")) pkg = "viva.republica.toss";
            if (pkg == null && scheme.equals("naversearchapp")) pkg = "com.nhn.android.search";
            String fallback = intent.getStringExtra("browser_fallback_url");
            if (pkg != null) {
                toast("결제 앱이 설치되어 있지 않아 설치 화면으로 이동해요");
                try {
                    startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=" + pkg)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
                } catch (ActivityNotFoundException e2) {
                    startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=" + pkg)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
                }
            } else if (fallback != null) {
                getBridge().getWebView().loadUrl(fallback);
            } else if (scheme.equals("tel")) {
                toast("이 기기에서는 전화를 걸 수 없어요. 카카오톡 상담을 이용해 주세요");
            } else if (scheme.equals("mailto") || scheme.equals("sms") || scheme.equals("smsto")) {
                toast("메시지를 보낼 앱을 찾을 수 없어요");
            } else {
                toast("결제 앱을 찾을 수 없어요 (" + scheme + ")");
            }
        }
        return true;
    }

    /**
     * 카카오톡 채널 상담(pf.kakao.com)·오픈채팅(open.kakao.com) 링크는 앱 안(웹뷰)에서 열면 맨슐랭 화면이 카카오 웹페이지로 바뀌어
     * 돌아오기 어려워요. 카카오페이 결제 때문에 *.kakao.com 은 앱 안 이동을 허용해 두었으니, 이 두 곳만 카카오톡 앱(없으면 브라우저)으로 열어요.
     */
    boolean openKakaoTalkLink(Uri uri) {
        String host = uri.getHost() == null ? "" : uri.getHost().toLowerCase();
        if (!(host.equals("pf.kakao.com") || host.equals("open.kakao.com"))) return false;
        try {
            startActivity(new Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            return true;
        } catch (ActivityNotFoundException e) {
            return false;
        }
    }

    /**
     * 앱 설정의 [휴대폰 설정 열기] 버튼(app-settings: 링크)은 이 앱의 알림 설정 화면을 열어요.
     * 아이폰은 같은 링크를 시스템이 맨슐랭 설정으로 열어 줘요.
     */
    boolean openAppSettings(Uri uri) {
        if (!"app-settings".equalsIgnoreCase(uri.getScheme())) return false;
        Intent details = new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + getPackageName())).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        Intent notif = Build.VERSION.SDK_INT >= 26
            ? new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, getPackageName()).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            : details;
        try {
            startActivity(notif);
        } catch (Exception e) {
            try {
                startActivity(details);
            } catch (Exception e2) {
                toast("휴대폰 설정 → 애플리케이션 → 맨슐랭 → 알림에서 켜 주세요");
            }
        }
        return true;
    }

    private class PayAwareClient extends BridgeWebViewClient {
        PayAwareClient(Bridge bridge) { super(bridge); }

        @Override
        public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
            if (openAppSettings(request.getUrl())) return true;
            if (openPaymentLink(request.getUrl().toString())) return true;
            if (openKakaoTalkLink(request.getUrl())) return true;
            return super.shouldOverrideUrlLoading(view, request);
        }
    }
}
