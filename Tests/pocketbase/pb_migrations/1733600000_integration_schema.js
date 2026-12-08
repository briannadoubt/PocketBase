/// Schema used by PocketBaseIntegrationTests (started by Tests/pocketbase/serve.sh).
///
/// - users: adds an auto-generated `username` identity field and makes `email` optional,
///   matching the SDK's @AuthCollection model (username/email/verified/emailVisibility).
/// - tags, posts, comments: the @BaseCollection models declared in IntegrationTests.swift.
migrate((app) => {
  const authed = "@request.auth.id != ''";
  const owner = "id = @request.auth.id";

  const users = app.findCollectionByNameOrId("users");
  users.fields.add(new TextField({
    name: "username",
    required: true,
    min: 3,
    max: 150,
    pattern: "^[\\w][\\w\\.\\-]*$",
    autogeneratePattern: "users[0-9]{6}",
  }));
  users.fields.getByName("email").required = false;
  users.indexes.push("CREATE UNIQUE INDEX `idx_users_username` ON `users` (`username` COLLATE NOCASE)");
  users.passwordAuth.identityFields = ["email", "username"];
  users.createRule = "";
  users.listRule = owner;
  users.viewRule = owner;
  users.updateRule = owner;
  users.deleteRule = owner;
  app.save(users);

  const timestamps = () => [
    new AutodateField({ name: "created", onCreate: true, onUpdate: false }),
    new AutodateField({ name: "updated", onCreate: true, onUpdate: true }),
  ];
  const rules = {
    listRule: authed,
    viewRule: authed,
    createRule: authed,
    updateRule: authed,
    deleteRule: authed,
  };

  const tags = new Collection({ type: "base", name: "tags", ...rules });
  tags.fields.add(new TextField({ name: "name", required: true }));
  timestamps().forEach((f) => tags.fields.add(f));
  app.save(tags);

  const posts = new Collection({ type: "base", name: "posts", ...rules });
  posts.fields.add(new TextField({ name: "title", required: true }));
  posts.fields.add(new RelationField({ name: "owner", collectionId: users.id, maxSelect: 1 }));
  posts.fields.add(new RelationField({ name: "tags", collectionId: tags.id, maxSelect: 999 }));
  timestamps().forEach((f) => posts.fields.add(f));
  app.save(posts);

  const comments = new Collection({ type: "base", name: "comments", ...rules });
  comments.fields.add(new TextField({ name: "text", required: true }));
  comments.fields.add(new RelationField({ name: "post", collectionId: posts.id, maxSelect: 1, cascadeDelete: true }));
  comments.fields.add(new RelationField({ name: "author", collectionId: users.id, maxSelect: 1 }));
  timestamps().forEach((f) => comments.fields.add(f));
  app.save(comments);
}, (app) => {
  for (const name of ["comments", "posts", "tags"]) {
    app.delete(app.findCollectionByNameOrId(name));
  }
  const users = app.findCollectionByNameOrId("users");
  users.fields.removeByName("username");
  users.indexes = users.indexes.filter((i) => !i.includes("idx_users_username"));
  users.passwordAuth.identityFields = ["email"];
  users.fields.getByName("email").required = true;
  app.save(users);
});
