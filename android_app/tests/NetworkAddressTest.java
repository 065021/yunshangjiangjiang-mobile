package cn.campus.jiangjiang;

public final class NetworkAddressTest {
    public static void main(String[] args) {
        check("192.168.1.101", "https://192.168.1.101:8766");
        check("https://10.0.0.2:8766/", "https://10.0.0.2:8766");
        check("172.31.1.2:8766", "https://172.31.1.2:8766");
        String[] blocked = {"http://192.168.1.101:8766", "https://192.168.1.101:8765", "https://192.168.1.101:8766/path",
                "https://192.168.1.101:8766/?query=secret", "https://user@192.168.1.101:8766", "https://example.com:8766",
                "127.0.0.1", "172.32.1.5", "192.168.1.256", "192.168.001.1", "https://192.168.1.1:8766#fragment", "192.168.1.1.evil.example", ""};
        for (String input : blocked) check(input, null);
        System.out.println("NetworkAddress: all checks passed");
    }
    private static void check(String input, String expected) {
        String actual = NetworkAddress.normalize(input);
        if (!java.util.Objects.equals(actual, expected)) throw new AssertionError(input + " => " + actual);
    }
}
