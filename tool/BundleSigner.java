// JDK-only AAB signing/verification. No Gradle, Flutter, downloads or private
// key material in arguments. The release workflow calls this only after QA.
import java.io.*;
import java.nio.file.*;
import java.security.*;
import java.security.cert.X509Certificate;
import java.security.interfaces.RSAPublicKey;
import java.util.*;
import java.util.jar.*;
import java.util.zip.ZipFile;
import jdk.security.jarsigner.JarSigner;

class BundleSigner {
    static void require(boolean ok, String message) {
        if (!ok) throw new IllegalArgumentException(message);
    }
    static boolean signature(String name) {
        String n = name.toUpperCase(Locale.ROOT);
        if (!n.startsWith("META-INF/")) return false;
        String rest = n.substring("META-INF/".length());
        return !rest.contains("/") && (rest.equals("MANIFEST.MF") ||
            rest.endsWith(".SF") || rest.endsWith(".RSA") || rest.endsWith(".DSA") ||
            rest.endsWith(".EC") || rest.startsWith("SIG-"));
    }
    static String fingerprint(X509Certificate cert) throws Exception {
        return HexFormat.of().withUpperCase().formatHex(
            MessageDigest.getInstance("SHA-256").digest(cert.getEncoded()));
    }
    static String expected(String value) {
        String result = value.replaceAll("[:\\s]", "").toUpperCase(Locale.ROOT);
        require(result.matches("[0-9A-F]{64}"), "Invalid certificate fingerprint");
        return result;
    }
    static boolean qaSubject(X509Certificate cert) {
        String subject = cert.getSubjectX500Principal().getName().toUpperCase(Locale.ROOT);
        return subject.contains("PLANNER QA ONLY") || subject.contains("ANDROID DEBUG");
    }
    static X509Certificate verify(Path file, String sha, boolean qa) throws Exception {
        Set<String> names = new HashSet<>();
        X509Certificate result = null;
        int count = 0;
        try (JarFile jar = new JarFile(file.toFile(), true)) {
            var entries = jar.entries();
            while (entries.hasMoreElements()) {
                JarEntry e = entries.nextElement();
                require(names.add(e.getName()), "Duplicate bundle entry");
                if (e.isDirectory() || signature(e.getName())) continue;
                try (InputStream in = jar.getInputStream(e)) {
                    in.transferTo(OutputStream.nullOutputStream());
                }
                CodeSigner[] signers = e.getCodeSigners();
                require(signers != null && signers.length == 1, "Unsigned or multi-signed bundle entry");
                var cert = (X509Certificate) signers[0].getSignerCertPath().getCertificates().get(0);
                require(fingerprint(cert).equals(expected(sha)), "Unexpected entry signer");
                require(qa ? cert.getSubjectX500Principal().getName().toUpperCase(Locale.ROOT).contains("PLANNER QA ONLY") : !qaSubject(cert),
                        "Unexpected QA/debug certificate identity");
                if (!qa) cert.checkValidity();
                result = cert;
                count++;
            }
        }
        require(count > 0 && result != null, "No signed payload");
        return result;
    }
    static char[] password(String name) {
        String value = System.getenv(name);
        require(value != null && !value.isBlank(), "Missing signing password");
        return value.toCharArray();
    }
    static void sign(Path unsigned, Path signed, String fingerprint, String qaFingerprint) throws Exception {
        String sha = expected(fingerprint);
        require(!sha.equals(expected(qaFingerprint)), "QA certificate cannot be used for upload");
        String alias = System.getenv("PLANNER_SIGNING_KEY_ALIAS");
        require(alias != null && !alias.isBlank(), "Missing signing alias");
        require(!alias.toLowerCase(Locale.ROOT).matches(".*(androiddebugkey|planner-qa).*"),
                "Forbidden QA/debug signing alias");
        char[] storePassword = password("PLANNER_SIGNING_STORE_PASSWORD");
        char[] keyPassword = password("PLANNER_SIGNING_KEY_PASSWORD");
        try {
            File keyFile = new File(Objects.requireNonNull(System.getenv("PLANNER_SIGNING_KEYSTORE")));
            KeyStore ks = KeyStore.getInstance(keyFile, storePassword);
            var entry = ks.getEntry(alias, new KeyStore.PasswordProtection(keyPassword));
            require(entry instanceof KeyStore.PrivateKeyEntry, "Upload alias is not a private key");
            var privateEntry = (KeyStore.PrivateKeyEntry) entry;
            var cert = (X509Certificate) privateEntry.getCertificate();
            require(fingerprint(cert).equals(sha), "Upload certificate mismatch");
            require(!qaSubject(cert), "QA/debug certificate cannot be used for upload");
            cert.checkValidity();
            require(cert.getPublicKey() instanceof RSAPublicKey &&
                    ((RSAPublicKey) cert.getPublicKey()).getModulus().bitLength() >= 2048,
                    "Expected owner-controlled RSA upload key (2048 bits or more)");
            require(cert.getNotAfter().getTime() - cert.getNotBefore().getTime() >= 365L * 86400000L,
                    "Short-lived test signing certificate cannot be used for upload");
            boolean created = false;
            try (ZipFile zip = new ZipFile(unsigned.toFile())) {
                require(zip.stream().noneMatch(e -> !e.isDirectory() && signature(e.getName())),
                        "Signing input must not contain existing signatures");
                try (OutputStream out = Files.newOutputStream(signed, StandardOpenOption.CREATE_NEW)) {
                    created = true;
                    new JarSigner.Builder(privateEntry).digestAlgorithm("SHA-256")
                        .signatureAlgorithm("SHA256withRSA").signerName("PLANNER").build().sign(zip, out);
                }
                verify(signed, sha, false);
            } catch (Exception failure) {
                if (created) Files.deleteIfExists(signed);
                throw failure;
            }
        } finally {
            Arrays.fill(storePassword, '\0');
            Arrays.fill(keyPassword, '\0');
        }
    }
    public static void main(String[] args) {
        try {
            if (args.length == 4 && args[0].equals("verify")) {
                require(args[3].equals("qa") || args[3].equals("upload"), "Invalid verification mode");
                verify(Path.of(args[1]), args[2], args[3].equals("qa"));
                System.out.println("Verified all bundle payload entries against expected certificate");
            } else if (args.length == 5 && args[0].equals("sign")) {
                sign(Path.of(args[1]), Path.of(args[2]), args[3], args[4]);
                System.out.println("Signing and complete entry verification passed");
            } else throw new IllegalArgumentException("Invalid signing invocation");
        } catch (Exception failure) {
            // Never print exception messages or stacks from key providers.
            System.err.println("Bundle signature gate failed (" + failure.getClass().getSimpleName() + "). Check public certificate, key configuration and bundle integrity.");
            System.exit(1);
        }
    }
}
