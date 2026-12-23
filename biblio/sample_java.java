/*
 * Sample Java for exercising Quillex highlighting and folding.
 *
 * Annotations, generics, javadoc, nested classes, lambdas, switch
 * expressions, text blocks — and blocks nested five deep in places,
 * which is what "fold to level 5" wants to see.
 */

package gallery.gofish.quillex.sample;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.function.BiConsumer;
import java.util.stream.Collectors;

/**
 * A toy tree, purely so there is something with structure.
 */
public final class SampleJava {

    public static final int MAX_DEPTH = 12;
    public static final double GOLDEN_RATIO = 1.6180339887498948;
    private static final long HEX_MASK = 0xDEAD_BEEFL;
    private static final int BINARY_FLAGS = 0b1010_1010;

    private static final String BANNER = """
            Sample Java
            ===========
            A text block, so the lexer has a multi-line string to chew on.
            """;

    public enum Kind {
        ROOT("root"),
        BRANCH("branch"),
        LEAF("leaf");

        private final String label;

        Kind(String label) {
            this.label = label;
        }

        public String label() {
            return label;
        }
    }

    public static final class Node {
        private final String name;
        private final double weight;
        private final Kind kind;
        private final List<Node> children = new ArrayList<>();

        public Node(String name, double weight, Kind kind) {
            this.name = name;
            this.weight = weight;
            this.kind = kind;
        }

        public Node add(Node child) {
            children.add(child);
            return this;
        }

        public List<Node> children() {
            return Collections.unmodifiableList(children);
        }

        public void walk(int depth, BiConsumer<Integer, Node> visitor) {
            visitor.accept(depth, this);

            if (depth < MAX_DEPTH) {
                for (Node child : children) {
                    if (child != null) {
                        child.walk(depth + 1, visitor);
                    }
                }
            }
        }

        public double totalWeight() {
            double[] total = {0.0};
            walk(0, (depth, node) -> total[0] += node.weight);
            return total[0];
        }

        @Override
        public String toString() {
            return String.format("%s(%s, %.2f)", kind.label(), name, weight);
        }
    }

    private SampleJava() {
        throw new AssertionError("no instances");
    }

    public static String summarise(Node root) {
        List<String> rows = new ArrayList<>();

        root.walk(0, (depth, node) -> {
            String indent = "  ".repeat(depth);
            double scaled = node.weight * GOLDEN_RATIO;
            rows.add(String.format("%s%-12s %10.4f", indent, node.name, scaled));
        });

        return String.join("\n", rows);
    }

    public static String classify(Object item) {
        return switch (item) {
            case null -> "empty";
            case Integer i when i > 0 -> "positive:" + (i * 2);
            case Integer i -> "non-positive:" + i;
            case String s -> {
                if (s.isEmpty()) {
                    yield "empty";
                } else if (s.length() > 255) {
                    yield "too-long";
                } else {
                    yield "string:" + s.strip();
                }
            }
            case List<?> list -> "list:" + list.size();
            default -> "unsupported";
        };
    }

    public static void main(String[] args) {
        System.out.println(BANNER);

        Node root = new Node("root", 1.0, Kind.ROOT);
        Node branch = new Node("branch", 2.5, Kind.BRANCH);

        branch.add(new Node("leaf-a", 3.25, Kind.LEAF))
              .add(new Node("leaf-b", 4.75, Kind.LEAF));
        root.add(branch);

        System.out.println(summarise(root));
        System.out.printf("total weight: %.3f%n", root.totalWeight());
        System.out.printf("mask = %d, flags = %d%n", HEX_MASK, BINARY_FLAGS);

        Map<String, Long> byKind = root.children().stream()
                .flatMap(node -> node.children().stream())
                .collect(Collectors.groupingBy(
                        node -> node.kind.label(),
                        Collectors.counting()));

        Optional.of(byKind)
                .filter(m -> !m.isEmpty())
                .ifPresent(m -> m.forEach((k, v) -> System.out.println(k + " -> " + v)));

        System.out.println(classify("a string"));
        System.out.println(classify(42));
        System.out.println(classify(null));
    }
}
