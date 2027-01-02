// Dialogen bruges kun ved »Log ind« og ligger derfor i sin egen fil (#622). Ét sted, så forhåndshentning og visning deler svaret.
export const hentLogin = () => import('./LoginDialog');
