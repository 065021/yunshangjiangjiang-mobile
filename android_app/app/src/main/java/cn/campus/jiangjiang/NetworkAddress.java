package cn.campus.jiangjiang;

import java.net.URI;

final class NetworkAddress {
    private NetworkAddress() { }

    static String normalize(String input) {
        try {
            String text = input.trim();
            if (!text.contains("://")) text = "https://" + text + (text.contains(":") ? "" : ":8766");
            URI uri = new URI(text);
            String host = uri.getHost();
            if (!"https".equalsIgnoreCase(uri.getScheme()) || host == null || uri.getPort() != 8766
                    || uri.getRawUserInfo() != null || uri.getRawQuery() != null || uri.getRawFragment() != null
                    || (!uri.getRawPath().isEmpty() && !"/".equals(uri.getRawPath()))) return null;
            String[] parts = host.split("\\.", -1);
            if (parts.length != 4) return null;
            int[] numbers = new int[4];
            for (int i = 0; i < 4; i++) {
                if (!parts[i].matches("0|[1-9][0-9]{0,2}")) return null;
                numbers[i] = Integer.parseInt(parts[i]);
                if (numbers[i] > 255) return null;
            }
            boolean local = numbers[0] == 10 || (numbers[0] == 172 && numbers[1] >= 16 && numbers[1] <= 31)
                    || (numbers[0] == 192 && numbers[1] == 168);
            return local ? "https://" + host + ":8766" : null;
        } catch (Exception ex) { return null; }
    }
}
