package ca.weblite.objc;

/** The empty menu, see Client. */
public class Proxy {
	public Proxy sendProxy(String message, Object... args) {
		return this;
	}

	public int sendInt(String message, Object... args) {
		return 0;
	}

	public Object send(String message, Object... args) {
		return null;
	}

	public Object sendRaw(String message, Object... args) {
		return null;
	}
}
