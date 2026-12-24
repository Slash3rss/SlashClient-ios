package ca.weblite.objc;

/**
 * On a Mac the game changes the menu at the top of the screen through this class. An iPhone has no such menu and does not load the
 * library the original brings, so this one stands in its place and answers that the menu is empty.
 */
public class Client {
	private static final Client ONLY = new Client();

	public static Client getInstance() {
		return ONLY;
	}

	public Proxy sendProxy(String receiver, String message, Object... args) {
		return new Proxy();
	}
}
