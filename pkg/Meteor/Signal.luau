local REQUIRED_MODULE = require(script.Parent.Parent.Signal)
export type Connection = REQUIRED_MODULE.Connection 
export type Signal<T...> = REQUIRED_MODULE.Signal<T...>
return REQUIRED_MODULE
