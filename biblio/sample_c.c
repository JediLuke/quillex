/*
 * Sample C for exercising Quillex highlighting and folding.
 *
 * Preprocessor directives, block and line comments, string and char
 * literals, hex/octal/float constants, structs, enums, function
 * pointers, and blocks nested four deep.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

#define MAX_NODES 1024
#define GOLDEN_RATIO 1.6180339887498948
#define HEX_MASK 0xDEADBEEFu
#define OCTAL_PERMS 0755
#define UNUSED(x) ((void)(x))

#ifdef DEBUG
#define TRACE(fmt, ...) fprintf(stderr, "[trace] " fmt "\n", __VA_ARGS__)
#else
#define TRACE(fmt, ...) do { } while (0)
#endif

typedef enum {
    NODE_ROOT = 0,
    NODE_BRANCH,
    NODE_LEAF,
    NODE_INVALID = -1
} node_kind_t;

typedef struct node {
    char name[64];
    double weight;
    node_kind_t kind;
    struct node *children[8];
    size_t child_count;
} node_t;

typedef int (*visitor_fn)(const node_t *node, int depth, void *userdata);

static const char *KIND_NAMES[] = {
    "root",
    "branch",
    "leaf"
};

static node_t *node_new(const char *name, double weight, node_kind_t kind)
{
    node_t *node = calloc(1, sizeof(node_t));
    if (node == NULL) {
        return NULL;
    }

    strncpy(node->name, name, sizeof(node->name) - 1);
    node->weight = weight;
    node->kind = kind;
    node->child_count = 0;

    return node;
}

static int node_add(node_t *parent, node_t *child)
{
    if (parent == NULL || child == NULL) {
        return -1;
    }

    if (parent->child_count >= sizeof(parent->children) / sizeof(parent->children[0])) {
        return -2;
    }

    parent->children[parent->child_count++] = child;
    return 0;
}

static int node_walk(const node_t *node, int depth, visitor_fn visit, void *userdata)
{
    if (node == NULL || depth > 16) {
        return 0;
    }

    int visited = 1;
    if (visit(node, depth, userdata) != 0) {
        return -1;
    }

    for (size_t i = 0; i < node->child_count; i++) {
        const node_t *child = node->children[i];
        if (child != NULL) {
            int sub = node_walk(child, depth + 1, visit, userdata);
            if (sub < 0) {
                return sub;
            } else {
                visited += sub;
            }
        }
    }

    return visited;
}

static int print_visitor(const node_t *node, int depth, void *userdata)
{
    double *total = (double *)userdata;

    for (int i = 0; i < depth; i++) {
        fputs("  ", stdout);
    }

    const char *kind = (node->kind >= NODE_ROOT && node->kind <= NODE_LEAF)
        ? KIND_NAMES[node->kind]
        : "unknown";

    printf("%-12s %-8s %10.4f\n", node->name, kind, node->weight * GOLDEN_RATIO);
    *total += node->weight;

    return 0;
}

static void node_free(node_t *node)
{
    if (node == NULL) {
        return;
    }

    for (size_t i = 0; i < node->child_count; i++) {
        node_free(node->children[i]);
    }

    free(node);
}

int main(int argc, char **argv)
{
    UNUSED(argc);
    UNUSED(argv);

    node_t *root = node_new("root", 1.0, NODE_ROOT);
    node_t *branch = node_new("branch", 2.5, NODE_BRANCH);

    if (root == NULL || branch == NULL) {
        fprintf(stderr, "out of memory\n");
        return EXIT_FAILURE;
    }

    node_add(branch, node_new("leaf-a", 3.25, NODE_LEAF));
    node_add(branch, node_new("leaf-b", 4.75, NODE_LEAF));
    node_add(root, branch);

    double total = 0.0;
    int count = node_walk(root, 0, print_visitor, &total);

    TRACE("visited %d nodes", count);
    printf("visited %d nodes, total weight %.3f\n", count, total);
    printf("mask = %u, perms = %o, char = '%c'\n", HEX_MASK, OCTAL_PERMS, '\n');

    node_free(root);
    return EXIT_SUCCESS;
}
