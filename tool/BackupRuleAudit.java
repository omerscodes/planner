// Inspect the exact AAB's compiled protobuf XML using bundletool's AAPT schema.
// Invoked in Java source-file mode with the SHA-256-verified bundletool JAR.
import com.android.aapt.Resources.XmlNode;
import com.android.aapt.Resources.XmlElement;
import com.android.aapt.Resources.XmlAttribute;
import java.io.InputStream;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Set;
import java.util.Map;
import java.util.zip.ZipFile;

class BackupRuleAudit {
    private static final Set<String> DOMAINS = Set.of("root", "file", "database", "sharedpref",
        "external", "device_root", "device_file", "device_database", "device_sharedpref");

    static void require(boolean ok, String message) {
        if (!ok) throw new IllegalStateException(message);
    }

    static XmlElement read(ZipFile bundle, String file) throws Exception {
        var entry = bundle.getEntry("base/res/xml/" + file);
        require(entry != null, "Missing compiled backup rule " + file);
        try (InputStream in = bundle.getInputStream(entry)) {
            XmlNode root = XmlNode.parseFrom(in);
            require(root.hasElement(), "Missing root element");
            return root.getElement();
        }
    }

    static void exclusions(XmlElement section) {
        require(section.getAttributeCount() == 0, "Unexpected backup section attributes");
        Set<String> found = new HashSet<>();
        for (XmlNode node : section.getChildList()) {
            require(node.hasElement(), "Unexpected node in exclusion section");
            XmlElement child = node.getElement();
            require(child.getName().equals("exclude") && child.getChildCount() == 0,
                    "Unexpected backup include or element");
            Map<String, String> attrs = new HashMap<>();
            for (XmlAttribute attr : child.getAttributeList()) {
                require(attrs.put(attr.getName(), attr.getValue()) == null, "Duplicate rule attribute");
            }
            require(attrs.keySet().equals(Set.of("domain", "path")) && ".".equals(attrs.get("path")) &&
                DOMAINS.contains(attrs.get("domain")) && found.add(attrs.get("domain")),
                "Invalid or duplicate backup exclusion");
        }
        require(found.equals(DOMAINS), "Incomplete backup exclusion coverage");
    }

    public static void main(String[] args) throws Exception {
        require(args.length == 1, "Usage: BackupRuleAudit.java <AAB>");
        try (ZipFile bundle = new ZipFile(args[0])) {
            XmlElement legacy = read(bundle, "planner_backup_rules.xml");
            require(legacy.getName().equals("full-backup-content"), "Wrong legacy backup root");
            exclusions(legacy);
            XmlElement modern = read(bundle, "planner_data_extraction_rules.xml");
            require(modern.getName().equals("data-extraction-rules") && modern.getAttributeCount() == 0,
                "Wrong extraction root");
            Set<String> sections = new HashSet<>();
            for (XmlNode node : modern.getChildList()) {
                require(node.hasElement(), "Unexpected extraction node");
                XmlElement section = node.getElement();
                require(Set.of("cloud-backup", "device-transfer").contains(section.getName()) &&
                    sections.add(section.getName()), "Unexpected extraction section");
                exclusions(section);
            }
            require(sections.equals(Set.of("cloud-backup", "device-transfer")),
                "Missing cloud or transfer rules");
        }
        System.out.println("PASS: compiled legacy, cloud and device-transfer rules exclude all nine storage domains (27 exclusions).");
    }
}
